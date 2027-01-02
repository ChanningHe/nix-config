#!/usr/bin/env bash
set -euo pipefail

# host-age-key — manage the age key a host decrypts nix-secrets with.
#
# The key lives in nix-secrets as keys/age_host_key in secrets/<Host>.yaml, and
# on the host in /var/lib/sops-nix/key.txt. Commits and deploys stay manual.
# NixOS hosts are reached over ssh; a Mac has to run this itself.

# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

function usage() {
	cat <<'EOF'
Usage: just host-age-key <command> <Host>

  new      generate a key into nix-secrets; refuses if the host already has one
  install  copy the key from nix-secrets to the host, keeping any older key there
  rotate   replace the key in nix-secrets, then install it
  prune    drop the older keys from the host, once it runs a system that no
           longer needs them; older generations stop decrypting after this

New host:  new, add passwords/<user> to secrets/<Host>.yaml, install, commit + push nix-secrets, deploy
Rotation:  rotate, commit + push nix-secrets, deploy, prune
EOF
}

function die() {
	red "$1"
	exit 1
}

function public_key() { printf '%s\n' "$1" | age-keygen -y; }
function anchor() { yq ".keys.hosts[] | select(anchor == \"$host\")" "$SOPS_FILE"; }
function stored_key() { sops -d --extract '["keys"]["age_host_key"]' "$secret_file"; }
function has_stored_key() {
	[ -f "$secret_file" ] && [ "$(yq '.keys | has("age_host_key")' "$secret_file")" = true ]
}

# updatekeys alone keeps the data key, which the previous recipients could
# still recover from git history.
function reencrypt() {
	sops updatekeys -y "$1" >/dev/null || die "updatekeys failed for $1"
	sops rotate -i "$1"
	grep -qxF "recipient: $pub" <(sed 's/^[ -]*//' "$1") || die "$1 is not encrypted to the new key"
}

# The helpers assign globals (key, user, host), hence the subshells.
function write_new_key() {
	local identity empty
	identity=$(age-keygen 2>/dev/null)
	pub=$(public_key "$identity")
	(sops_update_age_key hosts "$host" "$pub")
	(sops_add_creation_rules "$USER" "$host")

	if [ ! -f "$secret_file" ]; then
		empty=$(sops encrypt --filename-override "$secret_file" <<<'keys: {}')
		printf '%s\n' "$empty" >"$secret_file"
	fi
	reencrypt "$secret_file"
	reencrypt secrets/shared.yaml
	if grep -qvE 'recipient: age1(pq|tagpq)1' <(grep 'recipient: ' "$secret_file"); then
		die "$secret_file still has a classic recipient, not storing the key in it"
	fi
	# Last, so that a stored key means every step before it succeeded
	printf '%s\n' "$identity" | jq -Rs . |
		sops set --value-stdin "$secret_file" '["keys"]["age_host_key"]'
	[ "$(stored_key)" = "$identity" ] || die "the key stored in $secret_file does not match"
	green "Stored a new key for $host in nix-secrets"
}

function load_stored_key() {
	has_stored_key || die "no key for $host in $secret_file, run: just host-age-key new $host"
	stored=$(stored_key) || die "cannot decrypt the key in $secret_file"
	pub=$(public_key "$stored")
	[ "$(anchor)" = "$pub" ] ||
		die "the key in $secret_file does not match .sops.yaml, rerun the command that was interrupted"
}

# Runs a script as root on the host with the stored key on stdin. Only a
# post-quantum key exchange may carry it.
function on_host() {
	if [ "$platform" = darwin ]; then
		[ "$(scutil --get LocalHostName)" = "$host" ] || {
			red "Run this on $host itself" >&2
			return 1
		}
		printf '%s\n' "$stored" | sudo env PATH=/run/current-system/sw/bin:/usr/bin:/bin sh -c "$1"
		return
	fi
	local rc=0
	printf '%s\n' "$stored" | ssh -o ControlPath=none -o ConnectTimeout=10 \
		-o KexAlgorithms=mlkem768x25519-sha256 "root@$host" "sh -c ${1@Q}" || rc=$?
	[ "$rc" -ne 255 ] || red "Could not connect to $host" >&2
	return "$rc"
}

function install_key() {
	load_stored_key
	# Without it the build still passes, but NixOS locks every password
	[ "$platform" = darwin ] || [ "$(yq 'has("passwords")' "$secret_file")" = true ] ||
		die "$secret_file has no passwords/<user>, add it first: cd ../nix-secrets && sops $secret_file"
	blue "Installing the key on $host (touch the YubiKey)"
	local keys
	# shellcheck disable=SC2016 # expands on the host
	keys=$(on_host 'set -eu
		umask 077
		f=/var/lib/sops-nix/key.txt
		mkdir -p "${f%/*}"
		trap "rm -f $f.new" EXIT
		cat >"$f.new"
		age-keygen -y "$f.new" >/dev/null
		if [ -s "$f" ]; then
			old=$(grep -vxFf "$f.new" "$f" || true)
			[ -z "$old" ] || printf "%s\n" "$old" >>"$f.new"
		fi
		age-keygen -y "$f.new"
		mv "$f.new" "$f"') || die "the key is not installed, run again later: just host-age-key install $host"
	[ "$(head -n 1 <<<"$keys")" = "$pub" ] || die "$host reports a different key"
	green "$host holds the key from nix-secrets"
	[ "$(wc -l <<<"$keys")" -eq 1 ] || yellow "$host still holds older keys, run after the deploy: just host-age-key prune $host"
	blue "Next: commit + push nix-secrets, just update-nix-secrets, $deploy"
}

function prune_keys() {
	load_stored_key
	blue "Pruning the keys on $host (touch the YubiKey)"
	# Both the running system and the one the next boot activates have to be
	# encrypted to the remaining key.
	local keys
	# shellcheck disable=SC2016 # expands on the host
	keys=$(on_host 'set -eu
		umask 077
		f=/var/lib/sops-nix/key.txt
		trap "rm -f $f.new" EXIT
		cat >"$f.new"
		pub=$(age-keygen -y "$f.new")
		manifests=
		for a in /run/current-system/activate /nix/var/nix/profiles/system/activate; do
			manifests="$manifests $(grep -oh "/nix/store/[^ ]*-manifest[^ ]*\.json" "$a")"
		done
		files=$(grep -oh "\"sopsFile\":\"[^\"]*\"" $manifests | cut -d\" -f4 | sort -u)
		[ -n "$files" ]
		for s in $files; do
			grep -qF "recipient: $pub" "$s" || { echo "$s is not encrypted to this key" >&2; exit 3; }
		done
		mv "$f.new" "$f"
		age-keygen -y "$f"') || die "nothing pruned; deploy $host first if its system is not encrypted to the key"
	[ "$keys" = "$pub" ] || die "$host reports a different key"
	green "$host holds only the key from nix-secrets"
}

for cmd in sops yq jq age-keygen ssh; do
	command -v "$cmd" >/dev/null || die "$cmd is missing, run: nix develop"
done

command=${1:-}
host=${2:-}
if [ $# -ne 2 ]; then
	usage
	exit 1
fi
git_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
[[ $host =~ ^[A-Za-z0-9-]+$ ]] || die "invalid host name: $host"
if [ -d "$git_root/hosts/nixos/$host" ]; then
	platform=nixos
	deploy="deploy $host"
elif [ -d "$git_root/hosts/darwin/$host" ]; then
	platform=darwin
	deploy="just switch"
else
	die "no such host: $host"
fi

# sops matches the creation rules against paths relative to .sops.yaml
cd "${nix_secrets_dir:?}"
SOPS_FILE=$PWD/.sops.yaml
secret_file=secrets/$host.yaml
stored=""
pub=""

case "$command" in
new)
	! has_stored_key || die "$secret_file already has a key; to replace it: just host-age-key rotate $host"
	write_new_key
	[ "$platform" = darwin ] || [ "$(yq 'has("passwords")' "$secret_file")" = true ] ||
		yellow "Add passwords/<user> first: cd ../nix-secrets && sops $secret_file"
	blue "Next: just host-age-key install $host"
	;;
install) install_key ;;
rotate)
	has_stored_key || die "no key for $host in $secret_file, run: just host-age-key new $host"
	blue "Checking that $host is reachable (touch the YubiKey)"
	on_host true || die "nothing changed"
	write_new_key
	install_key
	;;
prune) prune_keys ;;
*)
	usage
	exit 1
	;;
esac

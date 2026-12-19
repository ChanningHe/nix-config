#!/usr/bin/env bash
#
# deploy-rs front end. Probes each target's sshd before deploying, so a
# powered-off host neither stalls the run nor aborts a --targets batch.
# The probe is a bare TCP connect: no SSH auth, so no YubiKey touch.
#
# Usage: deploy-rs.sh HOST... [DEPLOY_ARGS...]
#        deploy-rs.sh --all [DEPLOY_ARGS...]
#
# Named hosts must all be reachable; --all skips (and lists) the ones that
# aren't. Arguments from the first one starting with "-" on go to deploy-rs.
# When the attic cache host is deployed together with others, it goes first
# on its own and the rest wait until attic serves its new system.
set -euo pipefail

# shellcheck disable=SC1091
source "$(dirname "$0")/helpers.sh"

CACHE_HOST="Annulatus"
PROBE_TIMEOUT=2

usage() {
	sed -n '7,8s/^# *//p' "$0"
}

deploy() {
	nix run .#deploy -- --skip-checks --host-status "$@"
}

# The node's hostname is its ~/.ssh/config alias; resolve it the way ssh would.
reachable() {
	local addr port
	read -r addr port < <(ssh -G "$1" </dev/null 2>/dev/null |
		awk '/^hostname /{h=$2} /^port /{p=$2} END{print h, p}')
	# shellcheck disable=SC2016 # expanded by the inner bash, not here
	timeout "$PROBE_TIMEOUT" bash -c ': <"/dev/tcp/$1/$2"' _ "$addr" "$port" 2>/dev/null
}

all=false
hosts=()
while (($#)); do
	case $1 in
	--all) all=true ;;
	-h | --help)
		usage
		exit 0
		;;
	-*) break ;;
	*) hosts+=("$1") ;;
	esac
	shift
done
args=("$@")

if $all; then
	((${#hosts[@]} == 0)) || {
		red "--all takes no host names"
		exit 1
	}
	nodes=$(nix eval --raw .#deploy.nodes --apply 'ns: toString (builtins.attrNames ns)')
	read -ra hosts <<<"$nodes"
fi
((${#hosts[@]})) || {
	usage
	exit 1
}

# An explicit --hostname replaces the alias address, so probing the alias is moot
up=("${hosts[@]}")
if [[ " ${args[*]-} " != *" --hostname"* ]]; then
	pids=()
	for h in "${hosts[@]}"; do
		reachable "$h" &
		pids+=($!)
	done
	up=()
	down=()
	for i in "${!hosts[@]}"; do
		if wait "${pids[$i]}"; then
			up+=("${hosts[$i]}")
		else
			down+=("${hosts[$i]}")
		fi
	done
	if ((${#down[@]})); then
		if ! $all; then
			red "unreachable (or unknown): ${down[*]}"
			exit 1
		fi
		yellow "skipping unreachable: ${down[*]}"
	fi
	((${#up[@]})) || {
		red "no reachable hosts"
		exit 1
	}
fi

targets=()
for h in "${up[@]}"; do
	[[ $h == "$CACHE_HOST" ]] || targets+=(".#$h")
done

if ((${#targets[@]} == 0)); then
	targets=(".#$CACHE_HOST")
elif ((${#targets[@]} < ${#up[@]})); then
	blue "Deploying cache host ${CACHE_HOST} first"
	deploy --targets ".#$CACHE_HOST" ${args[@]+"${args[@]}"}
	"$(dirname "$0")/wait-attic.sh" "$CACHE_HOST"
fi

blue "Deploying ${targets[*]}"
deploy --targets "${targets[@]}" ${args[@]+"${args[@]}"}

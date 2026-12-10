# shellcheck shell=bash
# Keeps a dotfiles checkout present and fast-forwarded, then runs its link
# script. Invariant: DIR is never deleted, reset or rewritten; the only thing
# ever removed is DIR.partial. Anything that needs a human ends up in a notice
# file. Exit: 0 no notice written this run, 1 notice written, 2 bad usage.
set -euo pipefail

usage() {
	echo "usage: dotfiles-sync DIR URL ATTEMPTS" >&2
	exit 2
}

[ "$#" -eq 3 ] && [ -n "$1" ] && [ -n "$2" ] && [[ $3 =~ ^[1-9][0-9]*$ ]] || usage

dir=$1
url=$2
attempts=$3
partial="$dir.partial"
state="$HOME/.local/state/dotfiles"
clone_timeout=${DOTFILES_CLONE_TIMEOUT:-120}
fetch_timeout=${DOTFILES_FETCH_TIMEOUT:-60}
retry_sleep=${DOTFILES_RETRY_SLEEP:-15}
max_reason_lines=3
max_notice_lines=6

export GIT_TERMINAL_PROMPT=0

notice=()

finish() {
	if [ "${#notice[@]}" -eq 0 ]; then
		exit 0
	fi
	notice[0]="${notice[0]} ($(date '+%Y-%m-%d %H:%M'))"
	mkdir -p "$state"
	printf '%s\n' "${notice[@]:0:max_notice_lines}" >"$state/notice.tmp"
	mv -f "$state/notice.tmp" "$state/notice"
	# After the rename, so a shell in between cannot mark the new notice seen.
	rm -f "$state/notice.seen"
	exit 1
}

clone() {
	local i rc
	for ((i = 1; i <= attempts; i++)); do
		rm -rf "$partial"
		rc=0
		{
			timeout "$clone_timeout" git clone --quiet -- "$url" "$partial" &&
				mv -T "$partial" "$dir"
		} || rc=$?
		[ "$rc" -ne 0 ] || return 0
		echo "dotfiles: clone attempt $i/$attempts failed (exit $rc)" >&2
		[ "$i" -eq "$attempts" ] || sleep "$retry_sleep"
	done
	rm -rf "$partial"
	return 1
}

# Keeps git's reason and the paths it names, drops its advice on what to run.
blocked_reason() {
	local line n=0
	while IFS= read -r line; do
		case $line in
		hint:* | Please* | Aborting | Updating*) continue ;;
		esac
		notice+=("$line")
		n=$((n + 1))
		[ "$n" -lt "$max_reason_lines" ] || break
	done <<<"$1"
}

# Returns 1 only when the fast-forward was refused; offline is not a problem.
update() {
	local out rc=0
	timeout "$fetch_timeout" git -C "$dir" fetch --quiet || rc=$?
	if [ "$rc" -ne 0 ]; then
		echo "dotfiles: fetch failed (exit $rc), treating as offline" >&2
		return 2
	fi
	# blocked_reason parses this output, so it must not be translated. Set via
	# env, not a bash temporary assignment: with no LANG/LC_* in the
	# environment, nixpkgs bash on macOS intermittently segfaults restoring the
	# locale inside a command substitution, which reads as a blocked update.
	if ! out=$(env LC_ALL=C git -C "$dir" merge --ff-only --quiet '@{upstream}' 2>&1); then
		notice+=("dotfiles: update blocked")
		blocked_reason "$out"
		# %q keeps the command pasteable and on one line whatever the path holds.
		notice+=("cd $(printf '%q' "$dir") && git status")
		return 1
	fi
}

link() {
	local out rc=0
	out=$(bash "$dir/getdots.sh" 2>&1) || rc=$?
	if [ "$rc" -ne 0 ]; then
		printf '%s\n' "$out" >&2
		notice+=("dotfiles: link failed, getdots.sh exited $rc")
		return 1
	fi
}

ok=1
if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
	if ! clone; then
		# The notice outlives the run and may be shown anywhere, so it never
		# quotes the URL; git's own errors on stderr carry the details.
		notice+=("dotfiles: not cloned" "git clone failed $attempts times")
		finish
	fi
elif [ ! -e "$dir/.git" ]; then
	notice+=("dotfiles: $dir is not a git repository" "it was left untouched")
	finish
else
	update || ok=0
fi

link || ok=0

if [ "$ok" -eq 1 ]; then
	rm -f "$state/notice" "$state/notice.seen"
fi
finish

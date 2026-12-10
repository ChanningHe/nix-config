# Each @test runs in its own subshell, so per-test overrides of DIR, HOME and
# NOTICE are meant to stay local.
# shellcheck disable=SC2030,SC2031
bats_require_minimum_version 1.5.0

setup() {
	SCRIPT="${DOTFILES_SYNC_SCRIPT:-$BATS_TEST_DIRNAME/../modules/home/dotfiles-sync.sh}"
	T="$BATS_TEST_TMPDIR"
	HOME="$T/home"
	UPSTREAM="$T/upstream"
	URL="file://$UPSTREAM"
	DIR="$T/dotfiles"
	NOTICE="$HOME/.local/state/dotfiles/notice"
	export HOME GIT_CONFIG_NOSYSTEM=1
	export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
	mkdir -p "$HOME"

	git init -q -b main "$UPSTREAM"
	cat >"$UPSTREAM/getdots.sh" <<'EOF'
echo getdots-output-marker
[ ! -e "$HOME/fail-link" ] || exit 1
touch "$HOME/linked"
EOF
	printf 'a1\na2\na3\n' >"$UPSTREAM/a.conf"
	printf 'b1\nb2\nb3\n' >"$UPSTREAM/b.conf"
	git -C "$UPSTREAM" add -A
	git -C "$UPSTREAM" commit -qm init
}

upstream_commit() {
	printf '%s\n' "$2" >"$UPSTREAM/$1"
	git -C "$UPSTREAM" add -A
	git -C "$UPSTREAM" commit -qm "change $1"
}

clone_dir() {
	git clone -q "$URL" "$DIR"
}

head_of() {
	git -C "$1" rev-parse HEAD
}

# Puts a wrapper for command $1 first on PATH that runs $2 before delegating
# to the real command.
fake() {
	local real
	real=$(command -v "$1")
	mkdir -p "$T/bin"
	{
		printf '#!%s\n' "$BASH"
		printf 'real=%q\n' "$real"
		printf '%s\n' "$2"
		# shellcheck disable=SC2016
		printf 'exec "$real" "$@"\n'
	} >"$T/bin/$1"
	chmod +x "$T/bin/$1"
	PATH="$T/bin:$PATH"
}

# Runs "$@" with stdout on a pseudo-terminal and prints its output without
# the \r the terminal adds or the ^D that BSD script echoes for stdin's EOF.
in_tty() {
	local out rc=0
	if script --version >/dev/null 2>&1; then
		out=$(script -qec "$(printf '%q ' "$@")" /dev/null </dev/null) || rc=$?
	else
		out=$(script -q /dev/null "$@" </dev/null) || rc=$?
	fi
	out=${out//$'\r'/}
	printf '%s' "${out#^D$'\b\b'}"
	return "$rc"
}

@test "missing checkout is cloned and linked" {
	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ ! -e "$DIR.partial" ]
	[ -e "$HOME/linked" ]
	[ ! -e "$NOTICE" ]
}

@test "failed clone is retried until upstream appears" {
	mv "$UPSTREAM" "$T/staged"
	fake git "for a; do [ \"\$a\" = clone ] || continue
\"\$real\" \"\$@\" && exit 0
rc=\$?
[ -e '$UPSTREAM' ] || mv '$T/staged' '$UPSTREAM'
exit \$rc
done"

	DOTFILES_RETRY_SLEEP=1 run bash "$SCRIPT" "$DIR" "$URL" 5

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ -e "$HOME/linked" ]
}

@test "exhausted clone attempts leave no checkout and write a notice" {
	DOTFILES_RETRY_SLEEP=0 run bash "$SCRIPT" "$DIR" "file://$T/nowhere" 2

	[ "$status" -eq 1 ]
	[ ! -e "$DIR" ]
	[ ! -e "$DIR.partial" ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: not cloned"* ]]
	[[ "$(cat "$NOTICE")" != *nowhere* ]]
}

@test "failed rename of the partial clone counts as a failed clone" {
	# shellcheck disable=SC2016
	fake mv "[ \"\${!#}\" != '$DIR' ] || exit 1"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ ! -e "$DIR" ]
	[ ! -e "$DIR.partial" ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: not cloned"* ]]
}

@test "hung clone times out without leaving a half checkout" {
	# shellcheck disable=SC2016
	fake git 'for a; do [ "$a" != clone ] || { mkdir -p "${!#}/.git"; exec sleep 30; }; done'
	start=$SECONDS

	DOTFILES_CLONE_TIMEOUT=1 run bash "$SCRIPT" "$DIR" "$URL" 1

	[ $((SECONDS - start)) -lt 10 ]
	[ "$status" -eq 1 ]
	[ ! -e "$DIR" ]
	[ ! -e "$DIR.partial" ]
}

@test "leftover partial clone does not block cloning" {
	mkdir -p "$DIR.partial/.git"
	echo junk >"$DIR.partial/junk"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ ! -e "$DIR/junk" ]
	[ ! -e "$DIR.partial" ]
}

@test "existing directory that is not a repository is left untouched" {
	mkdir -p "$DIR"
	printf 'mine\n' >"$DIR/f"
	cp -R "$DIR" "$T/before"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ -e "$NOTICE" ]
	diff -r "$T/before" "$DIR"
}

@test "clean checkout fast-forwards to upstream" {
	clone_dir
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ ! -e "$NOTICE" ]
}

@test "local edits outside the upstream change survive the fast-forward" {
	clone_dir
	printf 'local\n' >"$DIR/b.conf"
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ "$(cat "$DIR/b.conf")" = local ]
}

@test "local edit overlapping upstream blocks the update and keeps the edit" {
	clone_dir
	printf 'a1\nlocal\na3\n' >"$DIR/a.conf"
	cp "$DIR/a.conf" "$T/before"
	before=$(head_of "$DIR")
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$before" ]
	cmp "$T/before" "$DIR/a.conf"
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: update blocked"* ]]
	grep -q 'a.conf' "$NOTICE"
	[ -e "$HOME/linked" ]
}

@test "diverged checkout is not updated" {
	clone_dir
	printf 'local\n' >"$DIR/b.conf"
	git -C "$DIR" commit -qam local
	before=$(head_of "$DIR")
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$before" ]
	[ "$(cat "$DIR/a.conf")" = "$(printf 'a1\na2\na3')" ]
	[ -e "$NOTICE" ]
}

@test "untracked file colliding with upstream is not overwritten" {
	clone_dir
	printf 'local\n' >"$DIR/new.conf"
	before=$(head_of "$DIR")
	upstream_commit new.conf upstream

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$before" ]
	[ "$(cat "$DIR/new.conf")" = local ]
	[ -e "$NOTICE" ]
}

@test "fetch that fails once is retried and fast-forwards" {
	clone_dir
	upstream_commit a.conf new
	fake git "for a; do [ \"\$a\" = fetch ] || continue
[ -e '$T/fetched' ] && break
touch '$T/fetched'
exit 1
done"

	DOTFILES_RETRY_SLEEP=0 run bash "$SCRIPT" "$DIR" "$URL" 3

	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ ! -e "$NOTICE" ]
}

@test "fetch that keeps failing replaces the notice and still links" {
	clone_dir
	git -C "$DIR" remote set-url origin "file://$T/nowhere"
	mkdir -p "$(dirname "$NOTICE")"
	echo old >"$NOTICE"

	DOTFILES_RETRY_SLEEP=0 run --separate-stderr bash "$SCRIPT" "$DIR" "$URL" 2

	[ "$status" -eq 1 ]
	[ "$(grep -c 'fetch attempt' <<<"$stderr")" -eq 2 ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: fetch failed"* ]]
	grep -qF "$(git -C "$DIR" rev-parse --short HEAD)" "$NOTICE"
	[[ "$(cat "$NOTICE")" != *nowhere* ]]
	[ -e "$HOME/linked" ]
}

@test "hung fetch with one attempt is cut off without a retry sleep" {
	clone_dir
	# shellcheck disable=SC2016
	fake git 'for a; do [ "$a" != fetch ] || exec sleep 30; done'
	start=$SECONDS

	DOTFILES_FETCH_TIMEOUT=1 DOTFILES_RETRY_SLEEP=30 run --separate-stderr bash "$SCRIPT" "$DIR" "$URL" 1

	[ $((SECONDS - start)) -lt 10 ]
	[ "$status" -eq 1 ]
	[ "$(grep -c 'fetch attempt' <<<"$stderr")" -eq 1 ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: fetch failed"* ]]
	[ -e "$HOME/linked" ]
}

@test "failed link writes a notice and shows the link output on stderr" {
	clone_dir
	touch "$HOME/fail-link"

	run --separate-stderr bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: link failed"* ]]
	[[ "$stderr" == *getdots-output-marker* ]]
}

# Systemd units and `env -i` callers have no LANG or LC_*; on macOS that once
# made bash crash restoring the locale after a temporary LC_ALL assignment,
# intermittently, so one run is not enough to see it.
@test "up-to-date sync without any locale in the environment never reports a problem" {
	clone_dir

	for _ in $(seq 25); do
		run env -i HOME="$HOME" PATH="$PATH" GIT_CONFIG_NOSYSTEM=1 bash "$SCRIPT" "$DIR" "$URL" 1

		[ "$status" -eq 0 ]
		[ ! -e "$NOTICE" ]
	done
}

@test "successful link output is not shown" {
	clone_dir

	run --separate-stderr bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[[ "$output" != *getdots-output-marker* ]]
	[[ "$stderr" != *getdots-output-marker* ]]
}

@test "notice and its seen marker are removed once sync succeeds" {
	clone_dir
	mkdir -p "$(dirname "$NOTICE")"
	echo old >"$NOTICE"
	touch "$NOTICE.seen"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ ! -e "$NOTICE" ]
	[ ! -e "$NOTICE.seen" ]
}

@test "writing a notice clears its seen marker" {
	mkdir -p "$DIR" "$(dirname "$NOTICE")"
	touch "$NOTICE.seen"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ -e "$NOTICE" ]
	[ ! -e "$NOTICE.seen" ]
}

@test "notice stays within six lines when many files and the link fail" {
	clone_dir
	for i in $(seq 10); do
		echo local >"$DIR/f$i.conf"
		echo upstream >"$UPSTREAM/f$i.conf"
	done
	git -C "$UPSTREAM" add -A
	git -C "$UPSTREAM" commit -qm many
	touch "$HOME/fail-link"

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ -e "$NOTICE" ]
	[ "$(wc -l <"$NOTICE")" -le 6 ]
}

@test "bad arguments exit 2 with usage and create nothing" {
	for args in "" "$DIR" "$DIR $URL" "$DIR $URL 1 extra" "$DIR $URL 0" "$DIR $URL -1" "$DIR $URL x"; do
		# shellcheck disable=SC2086
		run --separate-stderr bash "$SCRIPT" $args

		[ "$status" -eq 2 ]
		[ -n "$stderr" ]
		[ -z "$(ls -A "$HOME")" ]
		[ ! -e "$DIR" ]
		[ ! -e "$DIR.partial" ]
	done
}

@test "notice skipped by a non-terminal shell is shown once in a terminal" {
	command -v script >/dev/null || skip "script(1) is needed for a pseudo-terminal"
	snippet="$BATS_TEST_DIRNAME/../modules/home/dotfiles-notice.sh"
	mkdir -p "$DIR"
	run bash "$SCRIPT" "$DIR" "$URL" 1
	[ "$status" -eq 1 ]

	# Like an editor's `$SHELL -i -c` run from a terminal: stdout on a pipe.
	run in_tty bash -c "bash $(printf '%q' "$snippet") | cat"
	[ -z "$output" ]
	[ ! -e "$NOTICE.seen" ]

	run in_tty bash "$snippet"
	[ "$output" = "$(cat "$NOTICE")" ]

	run in_tty bash "$snippet"
	[ -z "$output" ]

	run bash "$SCRIPT" "$DIR" "$URL" 1
	[ "$status" -eq 1 ]
	run in_tty bash "$snippet"
	[ "$output" = "$(cat "$NOTICE")" ]
}

@test "shell notice prints nothing without a notice" {
	command -v script >/dev/null || skip "script(1) is needed for a pseudo-terminal"

	run in_tty bash "$BATS_TEST_DIRNAME/../modules/home/dotfiles-notice.sh"

	[ "$status" -eq 0 ]
	[ -z "$output" ]
	[ ! -e "$HOME/.local/state/dotfiles/notice.seen" ]
}

@test "checkout reached through a symlink is fast-forwarded in place" {
	clone_dir
	mv "$DIR" "$T/real"
	ln -s "$T/real" "$DIR"
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 0 ]
	[ "$(head_of "$T/real")" = "$(head_of "$UPSTREAM")" ]
	[ -L "$DIR" ]
	[ ! -e "$NOTICE" ]
}

@test "directory and HOME with spaces are cloned, updated and linked" {
	HOME="$T/my home"
	DIR="$T/my dot files"
	mkdir -p "$HOME"
	NOTICE="$HOME/.local/state/dotfiles/notice"

	run bash "$SCRIPT" "$DIR" "$URL" 1
	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[ -e "$HOME/linked" ]

	upstream_commit a.conf new
	run bash "$SCRIPT" "$DIR" "$URL" 1
	[ "$status" -eq 0 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
}

@test "blocked-update notice command works for a directory with spaces" {
	DIR="$T/my dot files"
	clone_dir
	printf 'a1\nlocal\na3\n' >"$DIR/a.conf"
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	cmd=$(grep '^cd ' "$NOTICE")
	run bash -c "$cmd && pwd"
	[ "$status" -eq 0 ]
	[ "${lines[-1]}" = "$DIR" ]
}

@test "detached HEAD is left alone and reported" {
	clone_dir
	git -C "$DIR" checkout -q --detach
	before=$(head_of "$DIR")
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$before" ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: update blocked"* ]]
	[ "$(wc -l <"$NOTICE")" -ge 3 ]
	[ -e "$HOME/linked" ]
}

@test "branch without upstream is left alone and reported" {
	clone_dir
	git -C "$DIR" checkout -q -b local-only
	before=$(head_of "$DIR")
	upstream_commit a.conf new

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$before" ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: update blocked"* ]]
	[ "$(wc -l <"$NOTICE")" -ge 3 ]
}

@test "checkout without getdots.sh is reported as a link failure" {
	git -C "$UPSTREAM" rm -q getdots.sh
	git -C "$UPSTREAM" commit -qm nolink

	run bash "$SCRIPT" "$DIR" "$URL" 1

	[ "$status" -eq 1 ]
	[ "$(head_of "$DIR")" = "$(head_of "$UPSTREAM")" ]
	[[ "$(head -n 1 "$NOTICE")" == "dotfiles: link failed"* ]]
}

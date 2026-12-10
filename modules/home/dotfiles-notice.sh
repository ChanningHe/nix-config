# shellcheck shell=bash
# Sourced by interactive bash and zsh, so it sticks to syntax both accept and
# leaves no variables behind. The sync removes notice.seen whenever it writes
# a notice, so its absence alone means the notice is new. Editors read the
# environment through `$SHELL -i -c` with stdout on a pipe; without the
# terminal check they would swallow the notice and mark it seen.
_dotfiles_state="$HOME/.local/state/dotfiles"
if [ -t 1 ] && [ -f "$_dotfiles_state/notice" ] && [ ! -e "$_dotfiles_state/notice.seen" ]; then
	cat "$_dotfiles_state/notice"
	touch "$_dotfiles_state/notice.seen"
fi
unset _dotfiles_state

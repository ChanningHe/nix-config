#!/usr/bin/env bash
#
# Rebuild the current host with nh.
#
# Usage: rebuild.sh [ACTION] [NH_ARGS...]
#   ACTION defaults to `switch`; everything after it is passed to nh,
#   e.g. `rebuild.sh switch --ask`, `rebuild.sh build -H OtherHost`.
set -euo pipefail

function red() {
	echo -e "\x1B[31m[!] $1 \x1B[0m" >&2
}
function green() {
	echo -e "\x1B[32m[+] $1 \x1B[0m"
}

ACTION=${1:-switch}
[[ $# -gt 0 ]] && shift

if ! command -v nh &>/dev/null; then
	red "nh not found. Run from inside 'nix develop'."
	exit 1
fi

nh_platform="os"
if [ "$(uname -s)" == "Darwin" ]; then
	nh_platform="darwin"

	# FIXME: This will break if HM tries to create the file. We should use environment variables instead
	mkdir -p ~/.config/nix || true
	CONF=~/.config/nix/nix.conf
	if [ ! -f $CONF ]; then
		# Enable nix-command and flakes to bootstrap
		cat <<-EOF >$CONF
			experimental-features = nix-command flakes
		EOF
	fi

	# Do some darwin pre-installation for bootstrapping
	if ! which git &>/dev/null; then
		echo "Installing xcode tools"
		xcode-select --install
	fi

	# https://docs.brew.sh/Installation
	if [ ! -e /opt/homebrew/bin/brew ]; then
		echo "Installing rosetta"
		# This is required for emulation of x86_64 binaries, so let's just
		# assume if they didn't install brew yet, they need this
		softwareupdate --install-rosetta --agree-to-license
		echo "Installing homebrew"
		export NONINTERACTIVE=1
		/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/master/install.sh)"
	fi
fi

green "====== ${ACTION^^} ======"
nh "$nh_platform" "$ACTION" . --show-trace "$@"
green "====== ${ACTION^^} COMPLETE ======"

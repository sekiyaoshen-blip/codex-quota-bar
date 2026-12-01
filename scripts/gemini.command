#!/bin/zsh
export PATH="$PATH:$HOME/.local/bin:$HOME/.local/share/mise/shims:/opt/homebrew/bin:/usr/local/bin"
cd "$HOME" || exit 1
exec agy --model gemini-4-neon-high

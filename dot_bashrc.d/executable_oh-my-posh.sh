#!/usr/bin/env bash

eval "$(oh-my-posh init bash --config ~/.config/oh-my-posh/OhMyPosh.json)"

# Runs before each prompt (Oh My Posh hook; must be defined after init).
# Claude Code names project dirs after the physical cwd with every
# non-alphanumeric character replaced by '-'.
set_poshcontext() {
    local dir
    dir=$(pwd -P)
    if [[ -d ~/.claude/projects/${dir//[^a-zA-Z0-9]/-} ]]; then
        export POSH_CLAUDE_PROJECT=1
    else
        unset POSH_CLAUDE_PROJECT
    fi
}

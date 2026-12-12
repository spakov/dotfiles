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

    # Flag a venv (anything with a pyvenv.cfg) in or directly under the cwd
    # when none of them is the active one. Unmatched globs stay literal and
    # fail -f, so no nullglob needed; `.[!.]*` skips `.` and `..`.
    local cfg venv found=
    unset POSH_INACTIVE_VENV
    for cfg in ./pyvenv.cfg ./*/pyvenv.cfg ./.[!.]*/pyvenv.cfg; do
        [[ -f $cfg ]] || continue
        venv=${cfg%/pyvenv.cfg}
        if [[ -n $VIRTUAL_ENV && $venv -ef $VIRTUAL_ENV ]]; then
            return
        fi
        [[ -n $found ]] || found=$venv
    done
    if [[ -n $found ]]; then
        [[ $found == . ]] && found=$(basename "$PWD") || found=${found#./}
        export POSH_INACTIVE_VENV=$found
    fi
}

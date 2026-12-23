#!/usr/bin/env bash

# Named 00- so Homebrew is on PATH before the other snippets need it.
if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv bash)"
fi

# project: cd into ~/Projects/<name> (or a subdirectory) with tab completion.
#   project            cd ~/Projects
#   project <name>     cd ~/Projects/<name>
#   project -e <name>  same, then open nvim there (LazyVim's projects picker remembers it)
project() {
    local edit=
    if [[ $1 == -e ]]; then
        edit=1
        shift
    fi
    cd -- ~/Projects/"$1" || return
    if [[ -n $edit ]]; then nvim .; fi
}

_project() {
    local cur=${COMP_WORDS[COMP_CWORD]} IFS=$'\n'
    [[ $cur == -* ]] && { COMPREPLY=(-e); return; }
    COMPREPLY=($(cd ~/Projects 2>/dev/null && compgen -d -S / -- "$cur"))
}
complete -o filenames -o nospace -F _project project

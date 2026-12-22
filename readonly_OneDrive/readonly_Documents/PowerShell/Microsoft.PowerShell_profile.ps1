fnm env --use-on-cd --shell powershell | Out-String | Invoke-Expression
oh-my-posh init pwsh --config (join-path $env:USERPROFILE .config\oh-my-posh\OhMyPosh.json) | Invoke-Expression
Import-Module -Name Terminal-Icons
Set-PSReadLineKeyHandler -Chord Ctrl+d -Function DeleteCharOrExit
Set-PSReadLineOption -EditMode Vi

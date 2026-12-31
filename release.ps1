# Publishes a new version of AutoTiler.
#   pwsh -File release.ps1             On your PC: runs all tests and pushes main. GitHub does the rest by itself.
#   pwsh -File release.ps1 -Publish    What GitHub runs after every push to main (.github\workflows\release.yml): publishes
#                                      the version in AutoTiler.ahk, unless it is out already.
# Before that, raise VERSION in AutoTiler.ahk, write in CHANGELOG.md what is new, and commit both on main.
param([switch]$Publish, [int]$WaitSec = 180)
Set-Location $PSScriptRoot
$PSNativeCommandUseErrorActionPreference = $false    # GitHub stops a script at any error, but a program that says no is an answer here

function Stop-Release($why) { Write-Host "Not released: $why"; exit 1 }

if ((Get-Content AutoTiler.ahk -Raw) -notmatch '(?m)^VERSION := "(\d+\.\d+\.\d+)"') { Stop-Release 'AutoTiler.ahk has no VERSION' }
$version = $Matches[1]
# What is new: everything between the heading of this version and the next heading
$new = "(?ms)^## $([regex]::Escape($version))\b[^\n]*\n(.*?)(?=^## |\z)"
$notes = if (((Get-Content CHANGELOG.md -Raw) -replace "`r") -match $new) { $Matches[1].Trim() }

if ($Publish) {
    gh release view "v$version" *> $null
    if ($LASTEXITCODE -eq 0) { Write-Host "Version $version is already out"; exit 0 }
    if (-not $notes) { Stop-Release "CHANGELOG.md does not say what is new in $version" }
    $file = Join-Path ([IO.Path]::GetTempPath()) "AutoTiler-$version.md"
    Set-Content $file $notes
    gh release create "v$version" AutoTiler.ahk --target $env:GITHUB_SHA --title "AutoTiler $version" --notes-file $file
    exit $LASTEXITCODE
}

if ((git branch --show-current) -ne 'main') { Stop-Release 'this is not the branch main' }
if (git status --porcelain) { Stop-Release 'something is not committed yet' }
if (-not $notes) { Stop-Release "CHANGELOG.md does not say what is new in $version" }
git fetch --quiet --tags origin
if ($LASTEXITCODE) { Stop-Release 'GitHub does not answer, or does not let this PC in' }
if (git tag --list "v$version") { Stop-Release "version $version is already out. Raise VERSION in AutoTiler.ahk" }
if (git rev-list HEAD..origin/main) { Stop-Release 'main on GitHub has changes that are missing here' }

pwsh -NoProfile -File tests/run.ps1 | Out-Host
if ($LASTEXITCODE) { Stop-Release 'a test failed' }
git push --quiet origin main
if ($LASTEXITCODE) { Stop-Release 'the push did not go through' }

Write-Host "Pushed. GitHub is publishing version $version ..."
$until = (Get-Date).AddSeconds($WaitSec)
while (-not (git ls-remote --tags origin "refs/tags/v$version")) {
    if ((Get-Date) -gt $until) {
        Write-Host "main is pushed, but GitHub has not published version $version. Its page Actions says why"
        exit 1
    }
    Start-Sleep 3
}
git fetch --quiet --tags origin
$page = (git remote get-url origin) -replace '^git@github\.com:', 'https://github.com/' -replace '\.git$'
Write-Host "Version $version is out: $page/releases/tag/v$version"

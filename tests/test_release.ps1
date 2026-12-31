# Publishing a new version. Nothing leaves this PC: "GitHub" is a second repository in a temporary folder, and gh, GitHub's own
# tool, is a stand-in that writes down what it is asked to do.
param([string]$Out)
$root = Join-Path ([IO.Path]::GetTempPath()) "AutoTilerRelease$PID"
$env:GIT_CONFIG_GLOBAL = 'NUL'; $env:GIT_CONFIG_NOSYSTEM = '1'    # The user's own settings are not involved
$env:GIT_AUTHOR_NAME = $env:GIT_COMMITTER_NAME = 'Test'; $env:GIT_AUTHOR_EMAIL = $env:GIT_COMMITTER_EMAIL = 'test@example.com'

function Report($line) { Add-Content $Out $line -Encoding utf8 }
function Expect($actual, $expected, $what) { if ("$actual" -cne "$expected") { $script:problems += "${what}: expected $expected, got $actual" } }
function Test($name, $body) {
    $script:problems = @(); $script:number++
    Copy-Item "$root\template" "$root\$number" -Recurse; Set-Location "$root\$number\pc"
    try { & $body } catch { $script:problems += "error: $_" }
    Report "$(if ($problems) { 'FAIL' } else { 'ok' }) $name"; $problems | ForEach-Object { Report "       $_" }
}
function Commit { git add -A; git commit --quiet -m 'Change' }
# Runs release.ps1 and keeps what it says and its exit code
function Release { $script:said = (pwsh -NoProfile -File release.ps1 @args 2>&1) -join "`n"; $script:code = $LASTEXITCODE }
function OnGitHub { git -C ..\github.git log --format=%s -1 main }

# Version 1.0.0 is out, and 1.1.0 is committed on this PC. "GitHub" publishes whatever reaches main.
New-Item -ItemType Directory "$root\template", "$root\bin" | Out-Null; Set-Location "$root\template"
git init --quiet --bare --initial-branch=main github.git
git init --quiet --initial-branch=main pc; Set-Location pc; git remote add origin ../github.git
New-Item -ItemType Directory tests | Out-Null
Copy-Item "$PSScriptRoot\..\release.ps1" . -ErrorAction SilentlyContinue
Set-Content tests\run.ps1 '"tests ran"; exit [int](Test-Path broken)'
Set-Content AutoTiler.ahk "; The script`nVERSION := `"1.0.0`"`n"
Set-Content CHANGELOG.md "# What is new`n`n## 1.0.0 (2026-01-01)`n`n- The first version`n"
Commit; git push --quiet origin main; git tag v1.0.0; git push --quiet origin v1.0.0
Set-Content AutoTiler.ahk "; The script`nVERSION := `"1.1.0`"`n"
Set-Content CHANGELOG.md "# What is new`n`n## 1.1.0 (2026-02-02)`n`n- **Something new**`n- And more`n`n## 1.0.0 (2026-01-01)`n`n- The first version`n"
git add -A; git commit --quiet -m 'Version 1.1.0'
$publishes = "#!/bin/sh`ngit tag v1.1.0 main 2>/dev/null || true`n"
[IO.File]::WriteAllText("$root\template\github.git\hooks\post-receive", $publishes)
Set-Content "$root\bin\gh.ps1" @'
Add-Content $env:GH_LOG ($args -join ' ')
if ($args[1] -eq 'view') { exit [int]($args[2] -ne $env:GH_OUT) }
Copy-Item $args[$args.IndexOf('--notes-file') + 1] "$env:GH_LOG.notes"; exit [int]$env:GH_FAILS
'@

Test 'a new version is tested and pushed, and it says when GitHub has published it' {
    Release
    Expect $code 0 'exit code'
    Expect (OnGitHub) 'Version 1.1.0' 'on GitHub'
    Expect ($said -match 'tests ran') True 'the tests ran'
    Expect ($said -match 'Version 1\.1\.0 is out') True "it says so ($said)"
}
Test 'nothing is pushed when a test fails' {
    Set-Content broken ''; Commit; Release
    Expect "$code $(OnGitHub)" '1 Change' 'exit code, and what is on GitHub'
    Expect ($said -match 'test') True "it says why ($said)"
}
Test 'nothing is pushed when something is not committed' {
    Set-Content new.txt ''; Release
    Expect "$code $(OnGitHub) $($said -match 'tests ran')" '1 Change False' 'exit code, what is on GitHub, and whether the tests ran'
    Expect ($said -match 'not committed') True "it says why ($said)"
}
Test 'only main is released' {
    git checkout --quiet -b other; Release
    Expect "$code $(OnGitHub)" '1 Change' 'exit code, and what is on GitHub'
}
Test 'a version that is out already is not released again' {
    git tag v1.1.0; git push --quiet origin v1.1.0; git tag -d v1.1.0 | Out-Null; Release
    Expect "$code $(OnGitHub)" '1 Change' 'exit code, and what is on GitHub'
    Expect ($said -match 'already out') True "it says why ($said)"
}
Test 'a version without a word on what is new is not released' {
    Set-Content CHANGELOG.md "# What is new`n`n## 1.0.0 (2026-01-01)`n`n- The first version`n"; Commit; Release
    Expect "$code $(OnGitHub)" '1 Change' 'exit code, and what is on GitHub'
    Expect ($said -match 'CHANGELOG') True "it says why ($said)"
}
Test 'changes on GitHub that are missing here are not passed over' {
    git clone --quiet ..\github.git ..\elsewhere 2>$null; Set-Content ..\elsewhere\other.txt ''
    git -C ..\elsewhere add -A; git -C ..\elsewhere commit --quiet -m 'Elsewhere'; [IO.File]::Delete("$root\$number\github.git\hooks\post-receive")
    git -C ..\elsewhere push --quiet origin main; Release
    Expect "$code $(OnGitHub)" '1 Elsewhere' 'exit code, and what is on GitHub'
    Expect ($said -match 'missing here') True "it says why ($said)"
}
Test 'it does not claim success when GitHub publishes nothing' {
    [IO.File]::Delete("$root\$number\github.git\hooks\post-receive"); Release -WaitSec 1
    Expect "$code $(OnGitHub)" '1 Version 1.1.0' 'exit code, and what is on GitHub'
    Expect ($said -match 'not published') True "it says so ($said)"
}

$env:PATH = "$root\bin;$env:PATH"; $env:GITHUB_SHA = 'abc123'
# Runs the step of release.yml the way GitHub starts it: any error stops it, and the exit code of the last program counts
$step = [regex]::Match((Get-Content "$PSScriptRoot\..\.github\workflows\release.yml" -Raw), '(?m)^\s*- run: (.+?)\s*$').Groups[1].Value
Set-Content "$root\step.ps1" "`$ErrorActionPreference = 'stop'`n$step`nif ((Test-Path -LiteralPath variable:\LASTEXITCODE)) { exit `$LASTEXITCODE }"
function OnPush { $script:said = (pwsh -NoProfile -Command ". '$root\step.ps1'" 2>&1) -join "`n"; $script:code = $LASTEXITCODE }
function Asked { if (Test-Path $env:GH_LOG) { Get-Content $env:GH_LOG } }
Test 'GitHub publishes the new version with the script and with what is new' {
    $env:GH_LOG = "$root\$number\log"; $env:GH_OUT = 'v1.0.0'; OnPush
    Expect $code 0 "exit code ($said)"
    Expect ((Asked)[-1] -replace '--notes-file .*') 'release create v1.1.0 AutoTiler.ahk --target abc123 --title AutoTiler 1.1.0 ' 'what gh is asked'
    Expect ((Get-Content "$env:GH_LOG.notes" -Raw).Trim() -replace "`r") "- **Something new**`n- And more" 'the text of the release'
}
Test 'GitHub publishes nothing when the version is out already' {
    $env:GH_LOG = "$root\$number\log"; $env:GH_OUT = 'v1.1.0'; OnPush
    Expect "$code $((Asked) -join '|')" '0 release view v1.1.0' 'exit code, and what gh is asked'
}
Test 'GitHub reports it when publishing fails' {
    $env:GH_LOG = "$root\$number\log"; $env:GH_OUT = 'v1.0.0'; $env:GH_FAILS = '1'; OnPush
    Expect $code 1 'exit code'
}

Set-Location ([IO.Path]::GetTempPath()); Remove-Item $root -Recurse -Force
Report 'done'

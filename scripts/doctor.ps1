<#
.SYNOPSIS
Checks that this Windows computer can run machines with vagrant-wsl2, and has
the tools to work on the plugin.

.DESCRIPTION
Changes nothing. The exit status is 1 if a check fails; warnings don't fail it.
Works in Windows PowerShell 5.1, so it can say when PowerShell 7 is missing.
doctor.sh is the one for macOS and Linux.

.EXAMPLE
powershell -ExecutionPolicy Bypass -File scripts/doctor.ps1
#>
$repo = Split-Path $PSScriptRoot
$name = 'vagrant-wsl2'
$script:errors = 0
$script:warnings = 0
$color = -not ([Console]::IsOutputRedirected -or $env:NO_COLOR)
$env:WSL_UTF8 = '1'

# `mise run` puts mise's tools on PATH itself. The doctor task passes the PATH
# from before that, to check what your own shell finds.
if ($env:DOCTOR_CALLER_PATH) { $env:PATH = $env:DOCTOR_CALLER_PATH }

function Write-Text([string]$Text, [string]$Color) {
    if ($script:color -and $Color) { Write-Host $Text -ForegroundColor $Color } else { Write-Host $Text }
}
function Section([string]$Title) { Write-Host ''; Write-Text "=== $Title ===" Cyan }
function Note([string]$Text) { Write-Text "  $Text" }
function Ok([string]$Text) { Write-Text "  [OK] $Text" Green }
function Write-Hint([string]$Hint) {
    if ($Hint) { $Hint -split '\r?\n' | ForEach-Object { Write-Text "         $_" } }
}
function Warn([string]$Text, [string]$Hint) {
    Write-Text "  [WARN] $Text" Yellow; Write-Hint $Hint; $script:warnings++
}
function Fail([string]$Text, [string]$Hint) {
    Write-Text "  [FAIL] $Text" Red; Write-Hint $Hint; $script:errors++
}
function Find([string]$Tool) {
    Get-Command $Tool -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty Source
}
# First dotted version number: "Vagrant 2.4.9" -> 2.4.9
function Get-Version([string]$Text) {
    if ($Text -match '\d+(\.\d+){1,3}') { [version]$Matches[0] }
}
# mise with this checkout's mise.toml. It also writes harmless warnings to
# stderr, so those lines are kept apart.
function Invoke-RepoMise {
    $script:miseErrors = @()
    Push-Location $repo
    try {
        & (Find mise) @args 2>&1 | ForEach-Object {
            if ($_ -is [Management.Automation.ErrorRecord]) { $script:miseErrors += "$_" } else { $_ }
        }
    } finally { Pop-Location }
}
# When mise has the tool, only its activation is missing, and `mise run` works
# without that
function Missing([string]$Level, [string]$Text, [string]$Hint, [string]$Tool) {
    if (Find mise) {
        Invoke-RepoMise which $Tool | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Warn "$Text, but mise has $Tool" 'Activate mise (see above), or use the mise tasks'
            return
        }
    }
    & $Level $Text $Hint
}

function Test-Wsl {
    Section 'Windows and WSL'
    $build = [Environment]::OSVersion.Version.Build
    # Chocolatey's make is 32-bit and starts a 32-bit PowerShell. That one finds
    # the real System32 as Sysnative, and the real architecture in ...W6432.
    $wow64 = [Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess
    $arch = if ($wow64) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    if ($build -ge 19041) { Ok "Windows build $build, $arch" }
    else { Fail "Windows build $build is too old for WSL2" 'Update to Windows 11, or Windows 10 build 19041 or later.' }

    # The same path as the plugin uses
    $system32 = if ($wow64) { 'Sysnative' } else { 'System32' }
    $wsl = Join-Path (Join-Path $env:SystemRoot $system32) 'wsl.exe'
    if (-not (Test-Path -LiteralPath $wsl)) {
        Fail "$wsl was not found" "In PowerShell as administrator, run this, then restart Windows:`nwsl --install --no-distribution"
        return
    }
    $output = (& $wsl --version 2>$null) -join "`n"
    $exit = $LASTEXITCODE
    $version = Get-Version $output
    $tested = Get-Version ((Get-Content (Join-Path $repo 'lib/vagrant-wsl2/wsl.rb')) -match 'TESTED = ')
    if ($exit -eq 0 -and $version -and $version -lt $tested) { Warn "WSL $version is older than $tested, the version the plugin was last tested with" 'mise run update-wsl, or: wsl --update' }
    elseif ($exit -eq 0 -and $version) { Ok "WSL $version" }
    else { Fail 'wsl --version failed: WSL is not installed, or is the old version built into Windows' "If it isn't installed, run this in PowerShell as administrator, then restart Windows:`nwsl --install --no-distribution`nIf it's the old version: wsl --update`nIf neither works, install the .msi file from https://github.com/microsoft/WSL/releases" }

    # On when the Virtual Machine Platform runs, which WSL2 needs
    $system = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    if ($system -and -not $system.HypervisorPresent) {
        Warn 'no hypervisor is running, so WSL2 may not start' "Turn on virtualization in the BIOS or UEFI. Then, in PowerShell as administrator, run this and restart Windows:`nwsl --install --no-distribution"
    } elseif ($system) { Ok 'the hypervisor for WSL2 is running' }
}

function Test-Vagrant {
    Section 'Vagrant and the plugin'
    $vagrant = Find vagrant
    if (-not $vagrant) {
        Fail 'vagrant is not on PATH' "Install it, then open a new terminal: mise run deps`nOr: https://developer.hashicorp.com/vagrant/install"
        return
    }
    $version = Get-Version ((& $vagrant --version 2>$null) -join "`n")
    if ($version -ge [version]'2.4') { Ok "Vagrant $version" }
    else { Fail "Vagrant $version is older than 2.4" 'https://developer.hashicorp.com/vagrant/install' }

    $plugins = @(& $vagrant plugin list 2>$null)
    $checkout = Get-Version (Get-Content (Join-Path $repo 'lib/vagrant-wsl2/version.rb') -Raw)
    $line = $plugins -match "^$name \(" | Select-Object -First 1
    if (-not $line) { Warn "the $name plugin is not installed in Vagrant" 'From this checkout: mise run install, or make install' }
    else {
        $installed = Get-Version ($line -replace "^$name ", '')
        if ($installed -eq $checkout) { Ok "$name $installed" }
        else { Warn "Vagrant has $name $installed, and this checkout is $checkout" 'To use this checkout: mise run install, or make install' }
    }
    if ($plugins -match '^vagrant-wsl2-provider \(') {
        Fail 'vagrant-wsl2-provider is installed too, and also names its provider wsl2' 'vagrant plugin uninstall vagrant-wsl2-provider'
    }
}

function Test-Mise {
    Section 'mise (optional)'
    if (-not (Find mise)) { Note 'Not installed. It can install the tools below: https://mise.jdx.dev'; return }
    $shims = if ($env:MISE_SHIMS_DIR) { $env:MISE_SHIMS_DIR }
             elseif ($env:MISE_DATA_DIR) { Join-Path $env:MISE_DATA_DIR 'shims' }
             else { Join-Path $env:LOCALAPPDATA 'mise\shims' }
    $entries = $env:PATH -split [IO.Path]::PathSeparator | ForEach-Object { $_.Trim('"').Replace('\', '/').TrimEnd('/') }
    if ($env:MISE_SHELL) { Ok "mise is activated ($env:MISE_SHELL)" }
    elseif ($entries -contains $shims.Replace('\', '/').TrimEnd('/')) { Ok 'mise is activated (shims on PATH)' }
    else {
        Warn "mise is installed but not activated, so your shell doesn't use its tools" "Add this line to your PowerShell profile (notepad `$PROFILE), then open a new terminal:`nmise activate pwsh --shims | Out-String | Invoke-Expression`nOr use the mise tasks, which work without it: mise run test"
    }

    $output = @(Invoke-RepoMise ls --current --missing --no-header)
    if ($LASTEXITCODE -ne 0) {
        if ("$script:miseErrors" -match 'trust') { Warn "mise doesn't trust this checkout's mise.toml yet" 'Read it, then run: mise trust' }
        else { Warn 'mise could not read its configuration' ($script:miseErrors -join "`n") }
    } elseif ($output) {
        $tools = ($output | ForEach-Object { ($_ -split '\s+')[0] }) -join ' '
        Warn "mise tools are not installed: $tools" 'mise install'
    } else { Ok 'the tools in mise.toml are installed' }
}

function Test-Development {
    Section 'Development'
    $install = 'Install Ruby 3.0 or later, for example with: mise install'
    $ruby = Find ruby
    if (-not $ruby) { Missing Fail 'ruby is not on PATH' $install ruby }
    else {
        $version = Get-Version ((& $ruby --version 2>$null) -join "`n")
        if ($version -lt [version]'3.0') { Missing Fail "Ruby $version at $ruby is too old" $install ruby }
        else {
            Ok "Ruby $version ($ruby)"
            & $ruby -rminitest -rrake -e 'exit' 2>$null | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Find rake)) { Ok 'minitest and rake' }
            else { Fail 'minitest or rake is missing (unit tests)' 'gem install minitest rake' }
        }
    }
    if (Find git) { Ok 'git' } else { Warn 'git is not on PATH' 'https://git-scm.com/downloads/win' }
    if (Find make) { Ok 'make' } else { Missing Warn 'make is not on PATH' 'Install it, for example with: mise install' make }
    if (Find pwsh) { Ok 'PowerShell 7' }
    else { Missing Warn 'pwsh (PowerShell 7) is not on PATH (scripts/smoke.ps1)' 'Install it, for example with: mise install' pwsh }
    if (Find gh) { Ok 'gh' }
    else { Missing Warn 'gh is not on PATH (gh attestation verify)' 'Install it, for example with: mise install' gh }
    Note 'make release also needs bash: run it in MSYS2, or with the bash of WSL.'
}

Write-Host "Checking this computer for $name"
Test-Wsl
Test-Vagrant
Test-Mise
Test-Development
Write-Host ''
Write-Host "$script:errors error(s), $script:warnings warning(s)"
exit [int]($script:errors -gt 0)

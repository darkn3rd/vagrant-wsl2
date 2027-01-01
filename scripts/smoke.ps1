<#
.SYNOPSIS
Runs a machine through up, provision, ssh, halt, up and destroy with the real
Vagrant and WSL.

.DESCRIPTION
Builds the gem from this checkout and installs it into a VAGRANT_HOME of its
own under the temp folder, so your plugins and boxes are not touched. The only
WSL distro it creates or removes is its own, named vagrant-wsl2-smoke-<source>.
Different sources can run at the same time.

.EXAMPLE
scripts/smoke.ps1 -Box C:\boxes\gentoo-wsl2-amd64.box

.EXAMPLE
scripts/smoke.ps1 -Image C:\images\gentoo.wsl

.EXAMPLE
scripts/smoke.ps1 -Distro Debian
#>
[CmdletBinding(DefaultParameterSetName = 'distro')]
param(
    [Parameter(Mandatory, ParameterSetName = 'box')][string]$Box,
    [Parameter(Mandatory, ParameterSetName = 'image')][string]$Image,
    [Parameter(Mandatory, ParameterSetName = 'distro')][string]$Distro,
    [Parameter(ParameterSetName = 'distro')][string]$CatalogUrl
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$env:WSL_UTF8 = '1'
$Source = $PSCmdlet.ParameterSetName
$repo = Split-Path $PSScriptRoot
$name = "vagrant-wsl2-smoke-$Source"
$work = Join-Path ([IO.Path]::GetTempPath()) "$name-$PID"
# A space and a quote in the path, to check they survive.
$project = Join-Path $work "it's a project"
$env:VAGRANT_HOME = Join-Path $work 'home'
$script:failed = 0

function Assert([string]$What, [bool]$Ok, $Actual) {
    if ($Ok) { Write-Host "  ok    $What"; return }
    Write-Host "  FAIL  $What (got: $Actual)" -ForegroundColor Red
    $script:failed++
}
function Vagrant-Ok {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    & vagrant @args | Out-Host
    Write-Host "  ($([int]$clock.Elapsed.TotalSeconds)s) vagrant $($args[0])"
    if ($LASTEXITCODE -ne 0) { throw "vagrant $args exited with status $LASTEXITCODE" }
}
function Get-MachineState {
    ((& vagrant status --machine-readable | Select-String ',state,') -split ',')[-1]
}

if ((& wsl.exe --list --quiet) -contains $name) { throw "distro $name already exists; remove it first" }

New-Item -ItemType Directory -Force $project, "$project/files/sub" | Out-Null
try {
    Push-Location $repo
    try { & gem build vagrant-wsl2.gemspec --output "$work/vagrant-wsl2.gem" | Out-Null }
    finally { Pop-Location }
    Set-Location $project
    Vagrant-Ok plugin install "$work/vagrant-wsl2.gem"

    $from = switch ($Source) {
        'image' { "wsl.image = '$($Image -replace '\\', '/')'" }
        'distro' { "wsl.distro = '$Distro'" + $(if ($CatalogUrl) { "; wsl.catalog_url = '$CatalogUrl'" }) }
        'box' { Vagrant-Ok box add --name smoke/box $Box; '' }
    }
    @"
Vagrant.configure("2") do |config|
  $(if ($Source -eq 'box') { 'config.vm.box = "smoke/box"' })
  config.vm.hostname = "smoke"
  config.vm.network "forwarded_port", guest: 80, host: 18085
  config.vm.provider(:wsl2) { |wsl| wsl.name = "$name"; $from }
  config.vm.provision "file", source: "files/.", destination: "/tmp/up"
  config.vm.provision "shell", inline: "echo ran >> /root/always", run: "always"
  config.vm.provision "shell", inline: "id -un > /tmp/root-ran; echo provisioned as `$(id -un)"
  config.vm.provision "shell", path: "user.sh", privileged: false, args: ["a b", "c"]
end
"@ | Set-Content Vagrantfile
    Set-Content -NoNewline -LiteralPath 'user.sh' -Value "#!/bin/sh`nprintf '%s|' `"`$(id -un)`" `"`$@`" > /tmp/user-ran`n"
    Set-Content -NoNewline -LiteralPath 'files/one.txt' -Value 'one'
    Set-Content -NoNewline -LiteralPath "files/sub/two é.txt" -Value 'two'

    & vagrant ssh -c 'true' 2>&1 | Out-Null
    Assert 'ssh -c fails before the machine is created' ($LASTEXITCODE -ne 0) $LASTEXITCODE
    Vagrant-Ok up
    Assert 'status is running' (($v = Get-MachineState) -eq 'running') $v
    Set-Content -NoNewline -LiteralPath up.txt -Value 'uploaded'
    Vagrant-Ok upload up.txt /tmp/new/dir/up.txt

    # One call for every check in the guest: starting Vagrant takes seconds.
    $checks = [ordered]@{
        'user is vagrant' = 'id -un', 'vagrant'
        'sudo, if the image has it, asks for no password' =
            'if command -v sudo >/dev/null; then sudo -n id -un; else echo root; fi', 'root'
        'hostname is set' = 'uname -n', 'smoke'
        'privileged provisioner is root' = 'cat /tmp/root-ran', 'root'
        'user provisioner and its arguments' = 'cat /tmp/user-ran', 'vagrant|a b|c|'
        'folder upload' = 'cat /tmp/up/one.txt /tmp/up/sub/two*', 'onetwo'
        'upload belongs to the user' = 'stat -c "%U %a" /tmp/up/one.txt', 'vagrant 644'
        'vagrant upload' = 'cat /tmp/new/dir/up.txt', 'uploaded'
        'no upload mounts left' = 'ls /run | grep -c vagrant-wsl2-', '0'
        'synced folder is readable' = 'cat /vagrant/files/one.txt', 'one'
        'synced folder is not world-writable' = 'stat -c "%U %a" /vagrant', 'vagrant 755'
        'synced folder is writable' = 'echo guest > /vagrant/from-guest && echo written', 'written'
    }
    $script = ($checks.Values | ForEach-Object { "echo `"=`$($($_[0]) 2>&1)`"" }) -join '; '
    $answers = @(& vagrant ssh -c $script) | Where-Object { $_ -like '=*' }
    $i = 0
    foreach ($what in $checks.Keys) {
        $actual = "$(@($answers)[$i++])".TrimStart('=')
        Assert $what ($actual -eq $checks[$what][1]) $actual
    }
    Assert 'Windows sees the file the guest wrote' ((Get-Content from-guest -ErrorAction Ignore) -eq 'guest') 'no file'
    & vagrant ssh -c 'exit 7' | Out-Null
    Assert 'ssh -c returns the exit status' ($LASTEXITCODE -eq 7) $LASTEXITCODE

    # An idle distro with nothing keeping it up was gone after 25 seconds.
    Start-Sleep 35
    Assert 'still running when idle' ((& wsl.exe --list --running --quiet) -contains $name) 'stopped'

    $v = (& vagrant up) -join "`n"
    Assert 'second up does nothing' ($v -match 'already running') $v
    # As an `up` that was interrupted before it mounted the folders leaves it.
    & wsl.exe -d $name -u root --cd / --exec sh -c 'umount /vagrant && rm /tmp/user-ran'
    if ($LASTEXITCODE -ne 0) { throw 'could not unmount /vagrant' }
    Vagrant-Ok up --provision
    $v = (& wsl.exe -d $name -u root --exec sh -c 'cat /vagrant/files/one.txt; echo; cat /tmp/user-ran; echo; grep -c ran /root/always') -join ' '
    Assert 'up --provision on a running machine mounts folders and provisions' ($v -eq 'one vagrant|a b|c| 3') $v
    Vagrant-Ok halt
    & vagrant ssh -c 'true' 2>&1 | Out-Null
    Assert 'ssh -c fails on a stopped machine' ($LASTEXITCODE -ne 0) $LASTEXITCODE
    Assert 'status is stopped' (($v = Get-MachineState) -eq 'stopped') $v
    Vagrant-Ok up
    Assert 'synced folder is back after halt and up' (($v = & vagrant ssh -c 'cat /vagrant/files/one.txt') -eq 'one') $v
    Vagrant-Ok destroy -f
    Assert 'distro is gone' (-not ((& wsl.exe --list --quiet) -contains $name)) 'still there'
    Assert 'disk is gone' (-not (Test-Path .vagrant/machines/default/wsl2/distro)) 'still there'
}
finally {
    if ((Test-Path "$project/.vagrant/machines/default/wsl2/id") -and
        ((& wsl.exe --list --quiet) -contains $name)) { & vagrant destroy -f | Out-Host }
    Set-Location $repo
    Remove-Item -Recurse -Force $work -ErrorAction Continue
}
if ($script:failed) { Write-Host "$script:failed check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed' -ForegroundColor Green

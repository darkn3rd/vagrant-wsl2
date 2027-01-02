<#
.SYNOPSIS
Runs two machines from one Vagrantfile with the real Vagrant and WSL.

.DESCRIPTION
Checks what smoke.ps1 can't with one machine: that each has its own distro,
disk, hostname and synced folder, that they reach each other on localhost, and
that halt and destroy act on one of them only.

Builds the gem from this checkout and installs it into a VAGRANT_HOME of its
own under the temp folder, so your plugins and boxes are not touched. The only
WSL distros it creates or removes are its own, vagrant-wsl2-smoke-multi-web and
vagrant-wsl2-smoke-multi-db. Port 18080 has to be free, and the distro needs
perl, which Debian and Ubuntu have.

.EXAMPLE
scripts/smoke-multi.ps1

.EXAMPLE
scripts/smoke-multi.ps1 -Distro Ubuntu

.EXAMPLE
scripts/smoke-multi.ps1 -Image C:\images\gentoo.wsl
#>
[CmdletBinding(DefaultParameterSetName = 'distro')]
param(
    [Parameter(ParameterSetName = 'distro')][string]$Distro = 'Debian',
    [Parameter(Mandatory, ParameterSetName = 'image')][string]$Image
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$env:WSL_UTF8 = '1'
$repo = Split-Path $PSScriptRoot
$folder = 'vagrant-wsl2-smoke-multi'
$names = "$folder-web", "$folder-db"
$work = Join-Path ([IO.Path]::GetTempPath()) "$folder-$PID"
$project = Join-Path $work $folder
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
    Write-Host "  ($([int]$clock.Elapsed.TotalSeconds)s) vagrant $args"
    if ($LASTEXITCODE -ne 0) { throw "vagrant $args exited with status $LASTEXITCODE" }
}
# "running stopped" for web and db
function Get-States {
    (& vagrant status --machine-readable | Select-String ',(web|db),state,' |
        Sort-Object { "$_" -match ',db,' } | ForEach-Object { ("$_" -split ',')[-1] }) -join ' '
}
function Get-Distros { @(& wsl.exe --list --quiet | Where-Object { $names -contains $_ }) -join ' ' }
# Runs every check of a machine in one call: starting Vagrant takes seconds.
function Test-Guest([string]$Machine, $Checks) {
    $script = ($Checks.Values | ForEach-Object { "echo `"=`$($($_[0]) 2>&1)`"" }) -join '; '
    $answers = @(& vagrant ssh $Machine -c $script) | Where-Object { $_ -like '=*' }
    $i = 0
    foreach ($what in $Checks.Keys) {
        $actual = "$(@($answers)[$i++])".TrimStart('=')
        Assert "${Machine}: $what" ($actual -eq $Checks[$what][1]) $actual
    }
}

if ($found = Get-Distros) { throw "$found already exists; remove it first" }

New-Item -ItemType Directory -Force "$project/web-files", "$project/db-files" | Out-Null
try {
    Push-Location $repo
    try { & gem build vagrant-wsl2.gemspec --output "$work/vagrant-wsl2.gem" | Out-Null }
    finally { Pop-Location }
    Set-Location $project
    Vagrant-Ok plugin install "$work/vagrant-wsl2.gem"

    $source = if ($Image) { "wsl.image = '$($Image -replace '\\', '/')'" } else { "wsl.distro = '$Distro'" }
    @'
Vagrant.configure("2") do |config|
  config.vm.provider(:wsl2) { |wsl| SOURCE }
  config.vm.provision "shell", inline: "uname -n > /var/tmp/provisioned"

  config.vm.define "web" do |web|
    web.vm.hostname = "smoke-web"
    web.vm.synced_folder "web-files", "/srv/files"
    web.vm.provision "shell", inline: "setsid perl /vagrant/listen.pl </dev/null >/tmp/listen.log 2>&1 & perl /vagrant/ask.pl"
  end

  config.vm.define "db" do |db|
    db.vm.hostname = "smoke-db"
    db.vm.synced_folder "db-files", "/srv/files"
  end
end
'@.Replace('SOURCE', $source) | Set-Content Vagrantfile
    Set-Content -NoNewline 'web-files/name.txt' -Value 'web'
    Set-Content -NoNewline 'db-files/name.txt' -Value 'db'
    Set-Content -NoNewline listen.pl -Value @'
use IO::Socket::INET;
my $server = IO::Socket::INET->new(Listen => 5, LocalAddr => "127.0.0.1", LocalPort => 18080, ReuseAddr => 1)
  or do { print "$!\n"; exit 1 };
while (my $client = $server->accept) { print $client "hello from web\n"; close $client }
'@
    Set-Content -NoNewline ask.pl -Value @'
use IO::Socket::INET;
for (1 .. 20) {
  if (my $server = IO::Socket::INET->new("127.0.0.1:18080")) { print <$server>; exit }
  select(undef, undef, undef, 0.25);
}
print "no answer: $@\n";
'@

    Vagrant-Ok up
    Assert 'both are running' (($v = Get-States) -eq 'running running') $v
    Assert 'each has its own distro' ((($v = Get-Distros) -split ' ').Count -eq 2) $v
    foreach ($machine in 'web', 'db') {
        Assert "${machine}: has its own disk" (Test-Path ".vagrant/machines/$machine/wsl2/distro/*.vhdx") 'no .vhdx file'
    }

    Test-Guest web ([ordered]@{
        'hostname'                    = 'uname -n', 'smoke-web'
        'provisioned as itself'       = 'cat /var/tmp/provisioned', 'smoke-web'
        'its own synced folder'       = 'cat /srv/files/name.txt', 'web'
        'writes to the shared folder' = 'echo web > /vagrant/from-web && echo written', 'written'
        'writes to its own disk'      = 'echo web > /var/tmp/only-web && echo written', 'written'
    })
    Test-Guest db ([ordered]@{
        'hostname'                             = 'uname -n', 'smoke-db'
        'provisioned as itself'                = 'cat /var/tmp/provisioned', 'smoke-db'
        'its own synced folder'                = 'cat /srv/files/name.txt', 'db'
        'sees what web wrote to /vagrant'      = 'cat /vagrant/from-web', 'web'
        "doesn't see what web wrote to its disk" = 'test -e /var/tmp/only-web && echo there || echo missing', 'missing'
        'reaches web on localhost'             = 'perl /vagrant/ask.pl', 'hello from web'
        "can't listen on a port that web uses" = 'timeout 5 perl /vagrant/listen.pl', 'Address already in use'
    })

    $answer = try {
        $client = [Net.Sockets.TcpClient]::new('localhost', 18080)
        $client.ReceiveTimeout = 5000
        [IO.StreamReader]::new($client.GetStream()).ReadLine()
    } catch { "$_" } finally { if ($client) { $client.Dispose() } }
    Assert 'Windows reaches web on localhost' ($answer -eq 'hello from web') $answer

    Vagrant-Ok halt db
    Assert 'halt db leaves web running' (($v = Get-States) -eq 'running stopped') $v
    Vagrant-Ok up db
    Test-Guest db ([ordered]@{
        'its synced folder is back' = 'cat /srv/files/name.txt', 'db'
        'still reaches web'         = 'perl /vagrant/ask.pl', 'hello from web'
    })
    Vagrant-Ok destroy -f db
    Assert 'destroy db leaves web running' (($v = Get-States) -eq 'running not_created') $v
    Assert 'only the distro of web is left' (($v = Get-Distros) -eq $names[0]) $v
    Vagrant-Ok destroy -f
    Assert 'both distros are gone' (-not ($v = Get-Distros)) $v
}
finally {
    if ((Test-Path "$project/.vagrant/machines/*/wsl2/id") -and (Get-Distros)) { & vagrant destroy -f | Out-Host }
    Set-Location $repo
    Remove-Item -Recurse -Force $work -ErrorAction Continue
}
if ($script:failed) { Write-Host "$script:failed check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed' -ForegroundColor Green

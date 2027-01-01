<#
.SYNOPSIS
Runs two web servers and a machine in front of them on a private_network with
the real Vagrant and WSL.

.DESCRIPTION
web1 and web2 both serve port 80 on an address of their own. lb asks both, and
Windows asks lb through a forwarded port. Checks that the addresses are there
when services start, that they survive a reload, and that a second project
can't take one that is in use.

Builds the gem from this checkout and installs it into a VAGRANT_HOME of its
own under the temp folder, so your plugins and boxes are not touched. The only
WSL distros it creates or removes are its own, whose names start with
vagrant-wsl2-smoke-private. Port 18093 and the addresses 10.213.77.10 to .12
have to be free, and the distro needs perl, which Debian and Ubuntu have.

.EXAMPLE
scripts/smoke-private.ps1

.EXAMPLE
scripts/smoke-private.ps1 -Image C:\images\gentoo.wsl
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
$base = 'vagrant-wsl2-smoke-private'
$work = Join-Path ([IO.Path]::GetTempPath()) "$base-$PID"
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
function Get-Distros { @(& wsl.exe --list --quiet | Where-Object { $_ -like "$base*" }) -join ' ' }
function Assert-Answer([string]$When) {
    $v = try { (Invoke-WebRequest 'http://localhost:18093/' -TimeoutSec 30 -NoProxy).Content } catch { "$_" }
    Assert "${When}: Windows reaches web1 and web2 through lb" ($v -eq 'web1 for 10.213.77.10, web2 for 10.213.77.10') $v
}

if ($found = Get-Distros) { throw "$found already exists; remove it first" }

New-Item -ItemType Directory -Force "$work/main", "$work/other" | Out-Null
try {
    Push-Location $repo
    try { & gem build vagrant-wsl2.gemspec --output "$work/vagrant-wsl2.gem" | Out-Null }
    finally { Pop-Location }
    Set-Location "$work/main"
    Vagrant-Ok plugin install "$work/vagrant-wsl2.gem"

    $source = if ($Image) { "wsl.image = '$($Image -replace '\\', '/')'" } else { "wsl.distro = '$Distro'" }
    @"
Vagrant.configure("2") do |config|
  { "web1" => "10.213.77.11", "web2" => "10.213.77.12", "lb" => "10.213.77.10" }.each do |name, ip|
    config.vm.define name do |machine|
      machine.vm.hostname = name
      machine.vm.network "private_network", ip: ip
      machine.vm.network "forwarded_port", guest: 80, host: 18093 if name == "lb"
      machine.vm.provider(:wsl2) { |wsl| wsl.name = "$base-#{name}"; $source }
      machine.vm.provision "shell", path: "web.sh", args: [ip]
    end
  end
end
"@ | Set-Content Vagrantfile
    @"
Vagrant.configure("2") do |config|
  config.vm.network "private_network", ip: "10.213.77.11"
  config.vm.provider(:wsl2) { |wsl| wsl.name = "$base-other"; $source }
end
"@ | Set-Content "$work/other/Vagrantfile"

    # A web server that only listens on the address, without Restart: it fails
    # for good if the address isn't there yet when the machine starts.
    Set-Content -NoNewline web.sh -Value @'
set -e
cat > /usr/local/bin/web.pl <<'EOF'
use IO::Socket::INET;
my ($ip) = @ARGV;
my $name = (split " ", `uname -n`)[0];
my $server = IO::Socket::INET->new(Listen => 5, LocalAddr => $name eq "lb" ? "0.0.0.0" : $ip, LocalPort => 80, ReuseAddr => 1) or die "$!\n";
sub get {
  my $peer = IO::Socket::INET->new(PeerAddr => "$_[0]:80", Timeout => 5) or return "no answer from $_[0]";
  print $peer "GET / HTTP/1.0\r\n\r\n";
  return (<$peer>)[-1];
}
while (my $client = $server->accept) {
  while (defined(my $line = <$client>)) { last if $line =~ /^\r?\n$/ }
  my $text = $name eq "lb" ? join(", ", map { get($_) } "10.213.77.11", "10.213.77.12") : "$name for " . $client->peerhost;
  print $client "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: " . length($text) . "\r\n\r\n$text";
  close $client;
}
EOF
cat > /etc/systemd/system/web.service <<EOF
[Service]
ExecStart=/usr/bin/env perl /usr/local/bin/web.pl $1
[Install]
WantedBy=multi-user.target
EOF
systemctl enable --now web
'@

    Vagrant-Ok up
    Assert-Answer 'after up'
    $v = & vagrant ssh web1 -c 'perl -MIO::Socket::INET -e "print IO::Socket::INET->new(PeerAddr => q(deb.debian.org:80), Timeout => 10) ? q(yes) : qq(no: \$@)"'
    Assert 'web1 has internet' ($v -eq 'yes') $v

    Vagrant-Ok reload web1
    Assert-Answer 'after reload web1'
    Vagrant-Ok halt
    Vagrant-Ok up
    Assert-Answer 'after halt and up'

    Set-Location "$work/other"
    $v = (& vagrant up 2>&1) -join "`n"
    Assert 'up stops when the address is taken' ($LASTEXITCODE -ne 0 -and $v -match 'address 10\.213\.77\.11') $v
    Set-Location "$work/main"
    Assert-Answer 'after that'
    Vagrant-Ok halt web1
    Set-Location "$work/other"
    Vagrant-Ok up
    $v = & vagrant ssh -c 'ip -4 -o addr show dev eth0 | grep -c 10.213.77.11/32'
    Assert 'up works when the address is free again' ($v -eq '1') $v

    Vagrant-Ok destroy -f
    Set-Location "$work/main"
    Vagrant-Ok destroy -f
    Assert 'all distros are gone' (-not ($v = Get-Distros)) $v
}
finally {
    foreach ($project in 'other', 'main') {
        if (Test-Path "$work/$project/.vagrant/machines/*/wsl2/id") { Set-Location "$work/$project"; & vagrant destroy -f | Out-Host }
    }
    Set-Location $repo
    Remove-Item -Recurse -Force $work -ErrorAction Continue
}
if ($script:failed) { Write-Host "$script:failed check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed' -ForegroundColor Green

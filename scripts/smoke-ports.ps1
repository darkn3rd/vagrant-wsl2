<#
.SYNOPSIS
Runs two projects whose guests both listen on port 80 with the real Vagrant
and WSL.

.DESCRIPTION
Project a forwards its port 80 to 18091 and project b its port 80 to 18092.
Checks that Windows reaches the right guest on each, that the guests still
reach the internet and each other, and that halt, up and reload keep it so.

Builds the gem from this checkout and installs it into a VAGRANT_HOME of its
own under the temp folder, so your plugins and boxes are not touched. The only
WSL distros it creates or removes are its own, vagrant-wsl2-smoke-ports-a and
vagrant-wsl2-smoke-ports-b. Ports 18091 and 18092 have to be free, and the
distro needs perl, which Debian and Ubuntu have.

.EXAMPLE
scripts/smoke-ports.ps1

.EXAMPLE
scripts/smoke-ports.ps1 -Image C:\images\gentoo.wsl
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
$base = 'vagrant-wsl2-smoke-ports'
$names = "$base-a", "$base-b"
$work = Join-Path ([IO.Path]::GetTempPath()) "$base-$PID"
$env:VAGRANT_HOME = Join-Path $work 'home'
$script:failed = 0

function Assert([string]$What, [bool]$Ok, $Actual) {
    if ($Ok) { Write-Host "  ok    $What"; return }
    Write-Host "  FAIL  $What (got: $Actual)" -ForegroundColor Red
    $script:failed++
}
function Vagrant-In([string]$Project) {
    Set-Location "$work/$Project"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    & vagrant @args | Out-Host
    Write-Host "  ($([int]$clock.Elapsed.TotalSeconds)s) ${Project}: vagrant $args"
    if ($LASTEXITCODE -ne 0) { throw "vagrant $args exited with status $LASTEXITCODE" }
}
function Get-Distros { @(& wsl.exe --list --quiet | Where-Object { $names -contains $_ }) -join ' ' }
function Get-Answer([string]$Address, [int]$Port) {
    try { (Invoke-WebRequest "http://${Address}:$Port/" -TimeoutSec 5 -NoProxy).Content } catch { "$_" }
}
function Assert-Answers([string]$When) {
    foreach ($address in 'localhost', '127.0.0.1', '[::1]') {
        Assert "${When}: ${address}:18091 is a" (($v = Get-Answer $address 18091) -eq 'hello from a') $v
        Assert "${When}: ${address}:18092 is b" (($v = Get-Answer $address 18092) -eq 'hello from b') $v
    }
}

if ($found = Get-Distros) { throw "$found already exists; remove it first" }

New-Item -ItemType Directory -Force "$work/a", "$work/b" | Out-Null
try {
    Push-Location $repo
    try { & gem build vagrant-wsl2.gemspec --output "$work/vagrant-wsl2.gem" | Out-Null }
    finally { Pop-Location }
    Vagrant-In a plugin install "$work/vagrant-wsl2.gem"

    $source = if ($Image) { "wsl.image = '$($Image -replace '\\', '/')'" } else { "wsl.distro = '$Distro'" }
    foreach ($project in @{ name = 'a'; port = 18091 }, @{ name = 'b'; port = 18092 }) {
        @"
Vagrant.configure("2") do |config|
  config.vm.hostname = "$($project.name)"
  config.vm.network "forwarded_port", guest: 80, host: $($project.port)
  config.vm.provider(:wsl2) { |wsl| wsl.name = "$base-$($project.name)"; $source }
  config.vm.provision "shell", path: "web.sh"
end
"@ | Set-Content "$work/$($project.name)/Vagrantfile"
        # A systemd service, to check that services start in the right network.
        Set-Content -NoNewline "$work/$($project.name)/web.sh" -Value @'
set -e
cat > /usr/local/bin/web.pl <<'EOF'
use IO::Socket::INET;
my $server = IO::Socket::INET->new(Listen => 5, LocalAddr => "0.0.0.0", LocalPort => 80, ReuseAddr => 1) or die "$!\n";
my $text = "hello from " . (split " ", `uname -n`)[0];
while (my $client = $server->accept) {
  while (defined(my $line = <$client>)) { last if $line =~ /^\r?\n$/ }
  print $client "HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: " . length($text) . "\r\n\r\n$text";
  close $client;
}
EOF
cat > /usr/local/bin/get.pl <<'EOF'
use IO::Socket::INET;
my $server = IO::Socket::INET->new(PeerAddr => $ARGV[0], Timeout => 10) or do { print "no answer: $@\n"; exit };
print $server "GET / HTTP/1.0\r\nHost: $ARGV[1]\r\n\r\n";
print((<$server>)[$ARGV[2] // -1]);
EOF
cat > /etc/systemd/system/web.service <<'EOF'
[Service]
ExecStart=/usr/bin/env perl /usr/local/bin/web.pl
Restart=on-failure
[Install]
WantedBy=multi-user.target
EOF
systemctl enable --now web
perl /usr/local/bin/get.pl deb.debian.org:80 deb.debian.org 0 > /root/internet
'@
    }

    Vagrant-In a up
    Vagrant-In b up
    Assert-Answers 'after up'

    Set-Location "$work/a"
    $checks = [ordered]@{
        'user is vagrant'                   = 'id -un', 'vagrant'
        'HOME is set'                       = 'echo $HOME', '/home/vagrant'
        'the provisioner had internet'      = 'sudo cat /root/internet | cut -c1-5', 'HTTP/'
        'a user has internet'               = 'perl /usr/local/bin/get.pl deb.debian.org:80 x 0 | cut -c1-5', 'HTTP/'
        'a reaches itself on localhost:80'  = 'perl /usr/local/bin/get.pl 127.0.0.1:80 x', 'hello from a'
        'synced folder is there'            = 'ls /vagrant/web.sh', '/vagrant/web.sh'
        # WSL can lose this handler for all distros when any of them stops.
        'Windows programs run, if WSL has the handler' =
            'if ls /proc/sys/fs/binfmt_misc | grep -q WSLInterop; then cd /mnt/c && /mnt/c/Windows/System32/cmd.exe /c echo hi | tr -d "\r"; else echo hi; fi', 'hi'
    }
    $script = ($checks.Values | ForEach-Object { "echo `"=`$($($_[0]) 2>&1)`"" }) -join '; '
    $answers = @(& vagrant ssh -c $script) | Where-Object { $_ -like '=*' }
    $i = 0
    foreach ($what in $checks.Keys) {
        $actual = "$(@($answers)[$i++])".TrimStart('=')
        Assert $what ($actual -eq $checks[$what][1]) $actual
    }
    Set-Location "$work/b"
    $address = (& vagrant ssh -c "ip -4 -o addr show dev eth0 | sed 's/.*inet //; s,/.*,,'").Trim()
    Set-Location "$work/a"
    $v = & vagrant ssh -c "perl /usr/local/bin/get.pl ${address}:80 x"
    Assert "a reaches b on $address" ($v -eq 'hello from b') $v

    $v = (& vagrant up) -join "`n"
    Assert 'second up does nothing' ($LASTEXITCODE -eq 0 -and $v -match 'already running' -and $v -notmatch '18091') $v

    Vagrant-In a halt
    Assert 'halt a leaves b reachable' (($v = Get-Answer localhost 18092) -eq 'hello from b') $v
    Vagrant-In a up
    Assert-Answers 'after halt and up'
    Vagrant-In b reload
    Assert-Answers 'after reload'

    # A port that is taken, by b
    (Get-Content "$work/a/Vagrantfile" -Raw) -replace 'host: 18091', 'host: 18092' | Set-Content "$work/a/Vagrantfile"
    Vagrant-In a halt
    $v = (& vagrant up 2>&1) -join "`n"
    Assert 'up stops when the port is taken' ($LASTEXITCODE -ne 0 -and $v -match '18092 is in use') $v
    (Get-Content "$work/a/Vagrantfile" -Raw) -replace 'host: 18092', 'host: 18092, auto_correct: true' | Set-Content "$work/a/Vagrantfile"
    $v = (& vagrant up 2>&1) -join "`n"
    $free = if ($v -match 'to (\d+) instead') { [int]$Matches[1] } else { 0 }
    Assert 'auto_correct picks another port' (($r = Get-Answer localhost $free) -eq 'hello from a') "$r $v"

    # Back to the shared network, where WSL offers the port itself
    (Get-Content "$work/a/Vagrantfile" -Raw) -replace 'config.vm.network.*', '' | Set-Content "$work/a/Vagrantfile"
    Vagrant-In a reload
    $v = & wsl.exe -d $names[0] -u root --exec sh -c 'test "$(readlink /proc/1/ns/net)" = "$(readlink /proc/self/ns/net)" && systemctl is-active web; readlink -f /sbin/init'
    Assert 'without forwarded ports a is in the shared network again' ("$v" -eq 'active /usr/lib/systemd/systemd') "$v"

    Vagrant-In a destroy -f
    Vagrant-In b destroy -f
    Assert 'both distros are gone' (-not ($v = Get-Distros)) $v
}
finally {
    foreach ($project in 'a', 'b') {
        if (Test-Path "$work/$project/.vagrant/machines/default/wsl2/id") { Set-Location "$work/$project"; & vagrant destroy -f | Out-Host }
    }
    Set-Location $repo
    Remove-Item -Recurse -Force $work -ErrorAction Continue
}
if ($script:failed) { Write-Host "$script:failed check(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All checks passed' -ForegroundColor Green

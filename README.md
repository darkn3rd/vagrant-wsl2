# vagrant-wsl2

<img src="images/vagrant_wsl2_wide.png" alt="vagrant-wsl2 logo" width="360">

A [Vagrant](https://www.vagrantup.com/) provider that runs machines as WSL2
distros on Windows. WSL2 is part of every edition of Windows, Home included,
so it needs neither Hyper-V Manager nor VirtualBox.

A machine can come from:

- a Vagrant box in the `wsl2` format, such as `hako/gentoo` (amd64) from
  [hako](https://github.com/darkn3rd/hako)
- a distro in the Microsoft catalog, the ones `wsl --list --online` shows
- any `.wsl` file or root filesystem tarball

## Requirements

- Windows 11, or a Windows 10 that can run the current WSL
- WSL (`wsl --version` must work), preferably up to date: `vagrant up` warns when
  it is older than the version the plugin was last tested with
- Vagrant 2.4 or later, installed in Windows and not inside a distro

Tested on:

| Windows | CPU | WSL | Vagrant (its Ruby) | vagrant-wsl2 | What was run |
| --- | --- | --- | --- | --- | --- |
| 11 Home 10.0.26300 | amd64 | 2.7.11.0 | 2.4.9 (3.3.8) | 0.1.0 | `scripts/smoke.ps1` passes with a local build of the `hako/gentoo` box (2026.12.27), with a Gentoo image file, and with Debian 1.26.0.0 from the Microsoft catalog; `scripts/smoke-ports.ps1` passes with that Gentoo box image, Debian 1.26.0.0 and Ubuntu 26.04.1; `scripts/smoke-private.ps1` passes with Debian and that Gentoo box image |
| 11 Home 10.0.26300 | amd64 | 3.0.5.0 | 2.4.9 (3.3.8) | 0.2.0 | `scripts/smoke.ps1`, `scripts/smoke-multi.ps1`, `scripts/smoke-ports.ps1` and `scripts/smoke-private.ps1` pass with Debian 1.26.0.0 |
| Server 2025 10.0.26100 | amd64 | 3.0.5.0 | 2.4.9 (3.3.8) | 0.1.0 | `scripts/smoke.ps1` passes with the `hako/gentoo` box (2026.12.29) and with Debian 1.26.0.0 from the Microsoft catalog; `vagrant up` downloads and starts `hako/gentoo` from its catalog |

Not tested yet: other distros in the Microsoft catalog, Windows 10, and Windows
on Arm. Add a row when you test another computer.

## Update WSL

```powershell
wsl --update
```

This stops all running distros, including the ones of Docker Desktop, so save your
work first. Windows asks for administrator permission. If nothing seems to happen,
look for the prompt in the taskbar. `wsl --version` shows the result.

## Install

```powershell
vagrant plugin install vagrant-wsl2
```

Or, without RubyGems.org, from this project's own gem repository on GitHub
Pages:

```powershell
vagrant plugin install vagrant-wsl2 --plugin-clean-sources --plugin-source https://darkn3rd.github.io/vagrant-wsl2/
```

If you have other plugins, Vagrant contacts their sources too, so this fails
while RubyGems.org is down. A downloaded gem still works then. Each
[GitHub release](https://github.com/darkn3rd/vagrant-wsl2/releases) has one:

```powershell
vagrant plugin install ./vagrant-wsl2-0.2.0.gem --plugin-clean-sources
```

`--plugin-clean-sources` keeps Vagrant from contacting RubyGems.org, which it
otherwise does in both cases. With the
[GitHub CLI](https://cli.github.com/), you can check that a gem from a GitHub
release was built by this repository's release workflow:

```powershell
gh attestation verify vagrant-wsl2-0.2.0.gem --repo darkn3rd/vagrant-wsl2
```

To install from a checkout instead, with Ruby installed:

```powershell
gem build vagrant-wsl2.gemspec --output vagrant-wsl2.gem
```

```powershell
vagrant plugin install ./vagrant-wsl2.gem
```

Don't install it next to
[vagrant-wsl2-provider](https://github.com/LeeShan87/vagrant-wsl2-provider), a
different plugin that also names its provider `wsl2`.

## Usage

From the Microsoft catalog, without a box:

```ruby
Vagrant.configure("2") do |config|
  config.vm.provider :wsl2 do |wsl|
    wsl.distro = "Debian"
  end
end
```

From a box in the `wsl2` format. `hako/gentoo` isn't in HashiCorp's registry, so
`box_url` tells Vagrant where to find it:

```ruby
Vagrant.configure("2") do |config|
  config.vm.box = "hako/gentoo"
  config.vm.box_url = "https://darkn3rd.github.io/hako/gentoo.json"
  config.vm.provider :wsl2
end
```

From a file:

```ruby
Vagrant.configure("2") do |config|
  config.vm.provider :wsl2 do |wsl|
    wsl.image = "images/my-distro.wsl"
  end
end
```

```powershell
vagrant up --provider wsl2
```

Supported commands: `up`, `halt`, `reload`, `destroy`, `ssh`, `provision`,
`upload`, `status`. Not supported: `suspend`, `resume`, `package`, `snapshot`
and `ssh-config`.

[example_vagrantfile/Vagrantfile](example_vagrantfile/Vagrantfile) lists every
option.

[examples](examples/README.md) has projects to try: one machine, two projects side
by side, and a load balancer with three web servers.

## Configuration

| Option | Default | Description |
| --- | --- | --- |
| `distro` | `nil` | Create the machine from this distro in the catalog. A name such as `FedoraLinux-44`, or a family such as `Fedora` for its default distro |
| `image` | `nil` | Create the machine from this `.wsl` file or tarball, a path or a URL |
| `image_checksum` | `nil` | SHA256 of `image`. An image from a URL is only kept for the next machine when this is set |
| `name` | `<folder>-<machine>` | Name of the distro in WSL |
| `install_dir` | under `.vagrant` | Folder for the virtual disk |
| `systemd` | `nil` | Turn systemd on or off; `nil` leaves it to the image |
| `conf` | `{}` | More settings for `/etc/wsl.conf`, for example `{ "interop" => { "appendWindowsPath" => false } }` |
| `route` | `false` | Let Windows reach the `private_network` addresses. Windows asks for permission; see [Networking](#reaching-a-private_network-address-from-windows) |
| `catalog_url` | the Microsoft one | Another catalog in the same format, for `distro` |

With `distro` or `image` set, `config.vm.box` is ignored, so one Vagrantfile
can use a box with VirtualBox and a catalog distro with WSL2.

There are no options for CPUs or memory: WSL has one setting for all distros
together, in `%UserProfile%\.wslconfig`.

## Multiple machines

One Vagrantfile can define several machines. Each is a WSL distro with a disk
of its own, and `vagrant up web` or `vagrant ssh db` act on one of them:

```ruby
Vagrant.configure("2") do |config|
  config.vm.provider(:wsl2) { |wsl| wsl.distro = "Debian" }

  config.vm.define "web" do |web|
    web.vm.hostname = "web"
    web.vm.synced_folder "site", "/srv/site"
  end

  config.vm.define "db" do |db|
    db.vm.hostname = "db"
  end
end
```

- Give each a `private_network` address, and they reach each other on it.
  Without one they share a network, where they reach each other on `localhost`
  and each service needs a port of its own. See [Networking](#networking).
- Set `name` and `install_dir` per machine, if at all. Two machines can't share
  them.
- `vagrant up` starts them one after the other.

## How it works

| Job | How |
| --- | --- |
| Find a catalog image | [`DistributionInfo.json`](https://github.com/microsoft/WSL/blob/master/distributions/DistributionInfo.json), the list `wsl --install` uses. The download is checked against its SHA256 and kept in `~/.vagrant.d/wsl2` |
| Create | `wsl --import`, so the first-run questions of a distro (user name, password) don't come up |
| Prepare | Adds the `vagrant` user (`config.ssh.username`) with passwordless sudo rules if the image doesn't have it |
| Configure | Sets the default user, `config.vm.hostname`, `systemd` and `conf` in `/etc/wsl.conf`, keeping the rest of the file |
| Run commands | `wsl.exe`, for provisioners and `vagrant ssh` alike. SSH isn't used |
| Know when it's ready | `systemctl is-system-running`; images without systemd are ready at once |
| Keep it running | A sleeping process in the guest. Without one, WSL stopped an idle distro after about 25 seconds |
| Stop | `wsl --terminate`, which lets systemd stop its services first |
| Delete | `wsl --unregister` |

Vagrant remembers a machine by the ID that WSL gives the distro, not by its
name. It never changes a distro it didn't create, and `vagrant up` stops with
an error if the name in `wsl.name` is taken.

### Why not SSH

WSL2 distros share one network by default, so only one can listen on port 22.
Each machine would need an SSH server on a port of its own, installed first in
images that don't have one. `wsl.exe` works with any image.

The consequences are that `vagrant ssh-config` prints an address that nothing
listens on, `vagrant ssh -- <ssh options>` ignores the options, and the
`rsync` synced folder type and the `ansible` provisioner don't work. Use
`ansible_local`. The `salt` provisioner with `masterless` works too, because it
installs and runs Salt in the guest.

### Synced folders

Folders are mounted with `drvfs`, the filesystem WSL uses for `/mnt/c`. Files
belong to the `vagrant` user, and unlike `/mnt/c` with its defaults, folders
aren't world-writable: Ansible ignores an `ansible.cfg` in a folder that is.
`mount_options`, `owner` and `group` work as usual. An owner or group that a
provisioner creates later has to be given as a number.

### Networking

Forwarded ports work as with other providers, so two projects can each have a
guest that listens on port 80:

```ruby
# Project A: http://localhost:8080
config.vm.network "forwarded_port", guest: 80, host: 8080
```

```ruby
# Project B: http://localhost:8081
config.vm.network "forwarded_port", guest: 80, host: 8081
```

Machines with a `private_network` address reach each other on it, also from
different projects:

```ruby
config.vm.define "web" do |web|
  web.vm.network "private_network", ip: "192.168.56.11"
end

config.vm.define "lb" do |lb|
  lb.vm.network "private_network", ip: "192.168.56.10"
  lb.vm.network "forwarded_port", guest: 80, host: 8080
end
```

WSL runs all distros in one network, where only one of them can have port 80. A
machine with a `private_network`, or with a `forwarded_port` whose `guest` and
`host` differ, therefore gets a network of its own:

- Only the forwarded ports are available in Windows, on `localhost` and not from
  other computers.
- Windows has no route to most `private_network` addresses. Use forwarded ports,
  or see [below](#reaching-a-private_network-address-from-windows).
- The guest has the address on `eth0`, and not on a second interface. With
  `type: "dhcp"`, or without a `private_network`, it only has an address from
  WSL, which changes at each start.
- It has its own `localhost`, so it can't reach other distros there.
- `vagrant up` stops if another running machine has the same address.
- `vagrant up` stops if a host port is in use, unless the port has
  `auto_correct: true`.
- The image needs systemd, the `ip` command and the NAT networking mode of WSL,
  which is the default. Without them, `vagrant up` says what is missing and the
  machine stays in the shared network.
- A terminal opened with `wsl -d <name>` is in the shared network. Use
  `vagrant ssh`.

Other machines stay in the shared network. WSL makes each port they listen on
available on `localhost` in Windows, under the same number. They reach each
other on `localhost`, and two of them can't listen on the same port.

`public_network`, IPv6 addresses and UDP ports are ignored, with a warning.
After you change a network setting, run `vagrant reload`.

#### Reaching a private_network address from Windows

Forwarded ports work on every computer. There are two ways to use the address
instead.

Without administrator rights, take an address from the range of WSL, which
Windows can already reach. This prints the address and prefix length that
Windows has in it, for example `172.29.16.1/20`:

```powershell
Get-NetIPAddress -AddressFamily IPv4 -InterfaceAlias "vEthernet (WSL*" | ForEach-Object { "$($_.IPAddress)/$($_.PrefixLength)" }
```

With that range, `ip: "172.29.30.11"` makes `http://172.29.30.11` work in
Windows. WSL picks the range. It differs between computers and can change, so
don't put such an address in a `Vagrantfile` you share.

For an address outside that range, such as `192.168.57.11`, Windows needs a
route. The plugin adds it with:

```ruby
config.vm.provider(:wsl2) { |wsl| wsl.route = true }
```

Only an administrator can add a route, so Windows asks for permission. An address
in the range of WSL never needs that. One route covers the subnet, and with it
all machines that have an address there. `vagrant up` asks again after Windows
restarts. If you decline, it warns and goes on.

It doesn't add a route when another adapter already has one that covers the
address, such as the host-only network of VirtualBox. The route of a VPN counts
too: with one to `10.0.0.0/8`, no `10.x` address gets a route. `vagrant up` names
the adapter. Use a forwarded port, or another range for `private_network`.

The permission can't be given in advance with a password or an environment
variable. Where nobody can answer, use forwarded ports, run Vagrant in a terminal
that is already an administrator, or add the route beforehand.

To add one yourself, in PowerShell as administrator:

```powershell
New-NetRoute -DestinationPrefix "192.168.57.11/32" -InterfaceAlias "vEthernet (WSL (Hyper-V firewall))" -PolicyStore ActiveStore
```

- Some versions of WSL name the adapter differently. This prints the name:
  `(Get-NetAdapter -IncludeHidden -Name "vEthernet (WSL*").Name`
- The route stays when the machine or WSL restarts, and after `vagrant destroy`,
  but not when Windows restarts.
- VirtualBox often uses `192.168.56.x` for its own host-only network. Use another
  range for WSL machines if you have both.

To remove it, also as administrator, with `192.168.57.0/24` if the plugin added
it:

```powershell
Remove-NetRoute -DestinationPrefix "192.168.57.11/32" -Confirm:$false
```

#### How it is set up

To give a machine its own network, the plugin points `/sbin/init` in the guest
to a script that creates a network namespace and starts systemd in it.
`systemd-socket-proxyd` forwards the ports. Removing the network settings from
the Vagrantfile undoes this at the next `vagrant reload`.

## Things to know

- **sudo may be missing.** Some images don't have it, for example a bare Gentoo
  stage3. The sudo rules for the user are in place for when you install it, and
  provisioners with `privileged: true` run as root without it.
- **Commands run with `LANG=C.UTF-8`.** WSL passes in the Windows display
  language, which the image may have no locale for. An interactive
  `vagrant ssh` keeps what WSL sets.
- **`systemd` can say `degraded`** while another distro is running, because
  distros share one cgroup tree and only one gets a systemd user session.
  `vagrant up` accepts that.
- **Starting takes longer with other distros running.** Alone, a distro is up in
  a few seconds. With several starting or stopping at once, WSL was seen to
  hold single commands for 10 seconds or more.
- **Windows programs can stop working in every distro**, with `Exec format
  error`, after any distro stops. WSL keeps one handler for them for all
  distros, and was seen to lose it without this plugin too. `wsl --shutdown`
  brings it back, and stops all distros.
- **The first connection to an IP address can be slow after WSL restarts.** Windows
  keeps sending to the old MAC address of WSL for some seconds, a
  [bug in WSL](https://github.com/microsoft/WSL/issues/42661). Machines with a
  network of their own announce their addresses when they start, which avoids it.
  The address of a machine in the shared network can still be slow.
- **A background process can be gone when the provisioner ends.** If a script
  ends right after starting something with `&`, WSL can stop it before it has
  detached. Use `setsid`, and give it a moment, or wait until it answers:

  ```ruby
  config.vm.provision "shell", inline: <<~SH
    setsid my-server </dev/null >/tmp/my-server.log 2>&1 &
    sleep 1
  SH
  ```

- **Don't name a machine with one hex digit**, such as `a` or `b`. Vagrant also
  takes a machine name as the start of an ID in its machine index, so `b` can
  mean another machine.
- **Changing `/etc/wsl.conf` settings** takes effect at the next `vagrant reload`.
  Removing one from the Vagrantfile (`hostname`, `systemd` or part of `conf`)
  leaves the old value in the guest: set the value you want, or edit the file.
- **wsl2 is not the default provider** when VirtualBox or Hyper-V is usable,
  unless the Vagrantfile has a `config.vm.provider :wsl2` line.

## Boxes

[example_box/README.md](example_box/README.md) describes the `wsl2` box format.

## Development

With [mise](https://mise.jdx.dev/), this installs the tools for working on the
plugin. The second command adds Vagrant if it's missing, with Chocolatey on
Windows or Homebrew on macOS:

```shell
mise install
```

```shell
mise run deps
```

`mise tasks` lists the other tasks, one for each Makefile target.

`mise run doctor` or `make doctor` checks the setup: WSL, Vagrant, the plugin,
the development tools and whether mise is activated. It changes nothing and
suggests a fix for each problem. Without Make or mise, on Windows:

```powershell
powershell -ExecutionPolicy Bypass -File scripts/doctor.ps1
```

The unit tests run on plain Ruby with minitest, without Vagrant or WSL. GitHub
runs them on Windows for every pull request:

```powershell
rake test
```

With GNU Make installed, `make` lists shortcuts for this and the other
development commands. Make is optional.

`scripts/smoke.ps1` (PowerShell 7) takes a real machine through its life in a
separate `VAGRANT_HOME`, and removes it afterwards. `scripts/smoke-multi.ps1`
does that with two machines, and `scripts/smoke-ports.ps1` with two projects
that both use port 80. `scripts/smoke-private.ps1` runs two web servers and a
machine in front of them on a `private_network`. They use Debian unless you pass
another `-Distro`:

```powershell
scripts/smoke.ps1 -Box path\to\gentoo-wsl2-amd64.box
```

```powershell
scripts/smoke.ps1 -Distro Debian
```

With Make, `make smoke`, `make smoke-multi`, `make smoke-ports` and
`make smoke-private` run them, and `make smoke-all` runs all four. Each takes
`DISTRO=name` or `IMAGE=file`, and `make smoke` also takes `BOX=file`:

```powershell
make smoke-all DISTRO=Ubuntu
```

Run them from PowerShell. An MSYS2 shell leaves out most of the Windows `PATH`
and clears `PATHEXT`, so it reports `pwsh: command not found`. To use one
anyway, set both for the command:

```shell
PATHEXT=".COM;.EXE;.BAT;.CMD" PATH="$PATH:/c/Program Files/PowerShell/7:/c/Program Files/Vagrant/bin" make smoke-all
```

### Releasing

A version can't be replaced on RubyGems.org, so run `scripts/smoke.ps1` on
Windows first. Then:

1. Change `VERSION` in `lib/vagrant-wsl2/version.rb` and merge that to `main`.
2. In an up-to-date `main` without uncommitted or untracked files:

```shell
make release
```

It checks that the version can be released, runs the tests and pushes the tag,
such as `v0.1.0`. It needs bash, git and curl. On Windows, run it in MSYS2, or in
PowerShell with a default WSL distro that has git and curl. The tag starts
[release.yml](.github/workflows/release.yml), which tests and builds the gem,
then publishes that one file to RubyGems.org and as a GitHub release, each with
a signed attestation. If one of the two is down, the other still goes ahead:
re-run the failed job later. What is already published is skipped.

If GitHub Actions is down, `make release-manual` publishes from your computer
instead, on macOS or Linux. It needs a RubyGems.org login and the GitHub CLI, and
the gem has no attestations.

After each release, [pages.yml](.github/workflows/pages.yml) rebuilds the gem
repository on GitHub Pages from the gems of all GitHub releases. Run it by hand
after changing or deleting a release, and after `make release-manual` once
GitHub Actions is back:

```shell
gh workflow run pages.yml
```

#### Setup

This was needed once, before the first release.

The release workflow uses
[trusted publishing](https://guides.rubygems.org/trusted-publishing/), so there
is no API key to store:

1. On RubyGems.org, add a pending trusted publisher for the gem `vagrant-wsl2`,
   with the repository `darkn3rd/vagrant-wsl2`, the workflow `release.yml` and
   the environment `release`. It expires after 12 hours, so add it on the day of
   the release. The first release makes it permanent.
2. In the GitHub repository, add an Actions variable `RUBYGEMS_OWNER_ID` with
   the account ID that the Pending Trusted Publishers page shows. It can be
   removed after the first release.

GitHub Pages needs GitHub Actions as the source under Settings > Pages.

## Trademarks

Vagrant and the Vagrant logo are trademarks of HashiCorp. Microsoft, Windows and
the Windows Subsystem for Linux logo are trademarks of the Microsoft group of
companies. This project is not affiliated with or endorsed by either company.

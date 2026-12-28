# The wsl2 box format

A `wsl2` box is a tar archive (gzip is optional) with these files at the top level:

| File | |
| --- | --- |
| `metadata.json` | `{ "provider": "wsl2", "architecture": "amd64" }` |
| `box.wsl` | The root filesystem: a tar archive, usually gzipped |
| `Vagrantfile` | Optional defaults, as in any box |

`box.wsl` is an ordinary `.wsl` file, so the same file also installs without
Vagrant, with `wsl --install --from-file box.wsl`.

## Why not the hyperv format

WSL2 uses Hyper-V technology, but a `hyperv` box can't work here, or the other
way round. A `hyperv` box is a virtual machine: a VHDX with partitions, a boot
loader and a kernel, plus settings for its virtual hardware. WSL brings its own
kernel, disk and network, and wants only the root filesystem. Hence a format
and a provider name of its own, `wsl2`.

## What the image needs

Only `sh` and the usual base tools (`mount`, `mountpoint`, `setsid`, `base64`),
with `useradd` or `adduser` if it has no `vagrant` user. A good box also has:

- a `vagrant` user with passwordless sudo, and `sudo` itself
- an `/etc/wsl.conf` with `systemd=true` under `[boot]` and `default=vagrant`
  under `[user]`
- no kernel, boot loader, `/etc/fstab` entries or network configuration
- an `/etc/resolv.conf` left to WSL
- systemd units that wait for a console or for hardware masked. In the Gentoo
  stage3 those are `systemd-firstboot`, which blocks the first boot, and
  `systemd-resolved`, which hangs on the DNS proxy of WSL

No SSH server is needed.

## Making one

With `metadata.json` as above, next to `box.wsl`:

```powershell
tar -cf my-distro.box metadata.json box.wsl
```

```powershell
vagrant box add --name me/my-distro my-distro.box
```

An installed distro can be the source: `wsl --export <distro> box.wsl --format tar.gz`.

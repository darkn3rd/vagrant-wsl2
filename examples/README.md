# Examples

Small projects to learn from, and to test the plugin by hand. Each one runs a web
server, and has a Makefile of its own. Every option of the provider is in
[example_vagrantfile/Vagrantfile](../example_vagrantfile/Vagrantfile) instead.

| Example | What it shows | Open |
| --- | --- | --- |
| **One machine** | | |
| [univm/debian](univm/debian) | A distro from the Microsoft catalog | <http://localhost:8080> |
| [univm/gentoo](univm/gentoo) | A Vagrant box, `hako/gentoo` | <http://localhost:8080> |
| [univm/custom-wsl](univm/custom-wsl) | A `.wsl` file, here the one of Rocky Linux | <http://localhost:8080> |
| **Two projects with one machine each** | | |
| [2x-univm/wsl2-wsl2](2x-univm/wsl2-wsl2) | Both use port 80, forwarded to two ports | <http://localhost:8080> and <http://localhost:8081> |
| [2x-univm/wsl2-virtualbox](2x-univm/wsl2-virtualbox) | WSL2 next to VirtualBox, with `hako/debian-13` | <http://localhost:8080> and <http://localhost:8081> |
| [2x-univm/wsl2-hyperv](2x-univm/wsl2-hyperv) | WSL2 next to Hyper-V, with `hako/gentoo` | <http://localhost:8080>, and the address that `vagrant up` prints |
| **One project with several machines** | | |
| [mmvm/private-network](mmvm/private-network) | A load balancer and three web servers on `192.168.57.x` | <http://localhost:8080> |
| [mmvm/wsl-range](mmvm/wsl-range) | The same, with addresses that Windows reaches directly | The addresses that `vagrant up` prints |

Most examples use port 8080, so run one at a time.

## Run one

You need the plugin, and GNU Make for the Makefiles. Without Make, the same
`vagrant` commands work in the folder that has the `Vagrantfile`.

With one machine:

```powershell
cd examples/univm/debian
```

```powershell
make up
```

```powershell
make test
```

`make test` opens the web page and runs a command with `vagrant ssh`. The other
targets are `ssh`, `provision`, `reload`, `status`, `halt` and `destroy`, and
`make` alone lists them.

With more than one, each target ends in the name of a machine or in `all`:

```powershell
cd examples/mmvm/private-network
```

```powershell
make up-all
```

```powershell
make ssh-web01
```

`make destroy` and `make destroy-all` don't ask first.

## Notes

- **univm/custom-wsl:** `make up` first downloads the image to `custom.wsl` in
  that folder. Put another file there to use your own, or pass
  `IMAGE_URL=https://...`. `make clean` deletes it.
- **2x-univm/wsl2-virtualbox** needs VirtualBox.
- **2x-univm/wsl2-hyperv** needs Hyper-V, which Windows Home doesn't have, and a
  terminal that is an administrator. Windows Server has no `Default Switch`:
  set `bridge` in `web02/Vagrantfile` to a switch of yours whose network has DHCP.
- **mmvm/private-network:** to open the web servers from Windows without `lb`,
  uncomment `wsl.route = true`. Windows then asks for permission.

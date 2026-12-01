# qvm

Quick Debian 13 VMs on Apple Silicon Macs, from the terminal. qvm is a single Bash script around
QEMU and Apple's Hypervisor.framework. A VM runs headless with a shell over ssh, or with an XFCE
desktop in a window.

```console
$ qvm new box               # a new VM in about half a minute
$ qvm cli box               # start it and open a shell over ssh
$ qvm cli box uname -a      # or run a single command
$ qvm new desk --desktop    # XFCE and Firefox, about two minutes
$ qvm gui desk              # the desktop in a window
$ qvm ls
NAME             TYPE     STATUS                       PORT   DISK
box              cli      running (headless)           2201    31M
desk             desktop  stopped                      2202   1.8G
```

## Install

Needs an Apple Silicon Mac and QEMU (`brew install qemu`). Tested on macOS 27 with QEMU 11.1.

```sh
git clone https://github.com/26zl/qvm.git
cd qvm
make install    # qvm to ~/.local/bin, zsh completion to ~/.local/share/zsh/site-functions
```

`make uninstall` removes it again, and `rm -rf ~/vm` deletes every VM and the Debian image.

## Commands

| Command | What it does |
|---|---|
| `qvm new NAME [--desktop] [--cpus N] [--mem 4G] [--disk 20G] [--keymap LAYOUT]` | Create a VM |
| `qvm cli [--offline] NAME [COMMAND...]` | Start it without a window and connect over ssh |
| `qvm gui NAME [--offline] [--no-clipboard]` | Start it with its screen in a window |
| `qvm stop NAME` | Shut it down |
| `qvm rm NAME [--yes]` | Delete it |
| `qvm ls` | List the VMs |
| `qvm pull` | Download the newest Debian image |
| `qvm prune [--yes]` | Delete Debian images that no VM uses |

Everything lives in `~/vm` (set `QVM_HOME` to move it). A VM's password is in
`~/vm/NAME/password`; sudo in the VM needs none.

## Good to know

- The first `qvm new` downloads Debian's official cloud image (about 430 MB) from a mirror and
  checks it against the `SHA512SUMS` on cloud.debian.org. Each VM is a thin overlay on that image.
- ssh listens on 127.0.0.1 only and uses qvm's own key, so your ssh agent, keys and config never
  reach the VM. There are no shared folders.
- A VM can reach the network and services on the Mac's loopback interface (as 10.0.2.2).
  `--offline` blocks both.
- While its window is open, a `qvm gui` VM shares the clipboard both ways: programs in the VM can
  read what you copy on the Mac and replace it. `--no-clipboard` turns that off.
- QEMU runs as your user, without a sandbox. Use the VMs as handy Linux machines, not for running
  untrusted code.

## Development

`make lint` and `make test` (bats; needs no QEMU). `make smoke` takes a real VM through its whole
life on a Mac.

## License

[MIT](LICENSE)

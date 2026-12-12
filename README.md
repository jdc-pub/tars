# tars

[![build](https://github.com/jdc-pub/tars/actions/workflows/build.yml/badge.svg)](https://github.com/jdc-pub/tars/actions/workflows/build.yml)

Fedora 44 COSMIC Atomic, built with `bootc` from a plain `Containerfile`.

| | |
| --- | --- |
| Base | `quay.io/fedora-ostree-desktops/cosmic-atomic:44`, pinned by digest in `digests.txt` |
| Packages | `packages.txt`; exact versions recorded in `manifest.txt` |
| Overlay | `system/`, copied onto `/` |
| Remote access | `sshd` (keys only) over Tailscale; public zone accepts DHCPv6 only |
| Security keys | `yubikey-manager`, `pam-u2f`, `yubico-piv-tool`, `fido2-tools` |
| Sensor log | `/var/log/tars/sensors.log`, every 2 s, fsynced; last three boots as `sensors.{1,2,3}.log` |
| Checks | `bootc container lint --fatal-warnings`; CI on every push and weekly |

## Install

On stock Fedora COSMIC Atomic:

```sh
git clone https://github.com/jdc-pub/tars ~/.local/share/tars
ln -s ~/.local/share/tars/bin/tars ~/.local/bin/tars
tars os build
sudo bootc switch --transport containers-storage localhost/tars:44
systemctl reboot
```

## Commands

| Command | |
| --- | --- |
| `tars os update` | bump + build, then offer to deploy |
| `tars os bump` | Move the base pin to the current digest |
| `tars os build` | Build, write `manifest.txt`, offer to commit |
| `tars os deploy` | `bootc upgrade`; reboot to apply |
| `tars os status` | Deployments and base pin age |
| `tars os changes` | Package diff between deployments (`--changelogs`) |
| `tars os drift` | `/etc` files changed from the image |
| `tars verify` | `packages.txt` and `manifest.txt` against the running system |
| `tars git …` | git in this repo from anywhere |

Roll back with `sudo bootc rollback` or the boot menu.

## Sensor log

| Setting | Default |
| --- | --- |
| `TARS_SENSOR_INTERVAL` | `2` s |
| `TARS_SENSOR_KEEP` | `1000` samples (file holds 1000–2000) |

After a crash: `tail /var/log/tars/sensors.1.log`.

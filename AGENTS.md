# tars

Fedora 45 COSMIC Atomic as a bootable container image, built from a plain `Containerfile` by GitHub Actions and published as `ghcr.io/jdc-pub/tars`. The host follows it with `bootc`. Run on the host, not in a container. Has `podman`, `skopeo`, `bootc` and `sudo` from stock Atomic.

## Layout

| Path | What it holds |
| --- | --- |
| `Containerfile` | Builds on `quay.io/fedora-ostree-desktops/cosmic-atomic:${FEDORA}`; `ARG FEDORA` is the one place the release is set. The base and the layered packages both float. No third-party code in the build. Brands `/usr/lib/os-release` (`PRETTY_NAME`, `IMAGE_ID=tars`, `IMAGE_VERSION`), sets OCI labels including the git revision, keeps the base's `org.opencontainers.image.version` (the Fedora compose), and ends with `bootc container lint --fatal-warnings`, so content left in `/var` or `/run` fails the build. |
| `.containerignore` | Allowlist: only `packages.txt` and `system/` reach the build context. |
| `packages.txt` | Layered RPM names, hand-edited, one per line; `#` starts a comment. They float. |
| `system/` | Overlay copied onto `/` in the image (`COPY system/ /`). Path under `system/` is the path in the image. Holds config such as `usr/lib/NetworkManager/conf.d/30-wifi-powersave.conf`. |
| `system/etc/firewalld/zones/` | `public` accepts only DHCPv6; `trusted` holds `tailscale0`. With `sshd` and `tailscaled` enabled in the image, SSH is reachable over Tailscale only. |
| `system/etc/ssh/sshd_config.d/` | sshd accepts public keys only. It prefers post-quantum hybrid key exchange (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`) and also allows elliptic curve exchange (`curve25519-sha256`, `ecdh-sha2-nistp*`) for Rex on iOS, which has no post-quantum support. sshd keeps the first value it reads, so `30-pq-kex.conf` must sort before Fedora's `40-redhat-crypto-policies.conf`. |
| `system/etc/rex/device-policy.jsonc` | Rex device policy: `allow_remote_access: false`, so Rex has no network listener, built-in Tailscale or pairing, whatever flags or user drop-ins ask for. Reach it from another machine with an `ssh://` host. Rex locks every feature if the file or its directory is not root-owned or is group- or world-writable. Check with `rex server device-policy`. |
| `system/etc/yum.repos.d/rex.repo` | Rex package repo (preview channel; no stable release yet). Copied before the dnf step in the `Containerfile`, so `rex` in `packages.txt` resolves. Switch channel by editing `name` and `baseurl`. Its signing key is vendored as `system/etc/pki/rpm-gpg/RPM-GPG-KEY-rex` (fingerprint `E286 36AC 7190 5C6D DE40 C1ED FAA6 B80F 6413 07A7`), so a key change shows up as a diff. The Fedora package `Rex` (Perl) conflicts with it; `system/etc/dnf/libdnf5.conf.d/50-tars-exclude-perl-rex.conf` excludes it so dnf cannot install it. |
| `system/etc/yum.repos.d/tailscale.repo` | Tailscale's own stable repo, for releases ahead of Fedora's (1.106 added post-quantum key exchange to the tunnel). Fedora also ships `tailscale`; dnf installs whichever is newer. Signing key vendored as `system/etc/pki/rpm-gpg/RPM-GPG-KEY-tailscale` (fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`). |
| `system/usr/lib/systemd/system/*.wants/` | Units enabled in the image, as symlinks. Enable a unit by adding one here, not with `RUN systemctl enable`. |
| `system/usr/lib/sysusers.d/` | System users the image needs. A package that creates its user with `useradd` needs an entry here, or the user never reaches an installed host. |
| `system/usr/libexec/tars/sensor-log` | Stdlib-Python sensor logger run by `tars-sensor-log.service`. Writes `/var/log/tars/sensors.log`, fsynced, last 1000-2000 samples, previous three boots kept as `sensors.N.log`. Read `sensors.1.log` after a crash. |
| `.github/workflows/build.yml` | CI: builds on pushes to `main`, pull requests, and on demand. The daily check at 06:17 UTC skips the build if the Fedora base digest matches the `org.opencontainers.image.base.digest` label on `:latest`. CI builds from the resolved digest and records it in that label. GitHub pauses schedules in a public repository after 60 days without activity; re-enable the workflow on the Actions page. After each build, `rpm-ostree compose build-chunked-oci` runs inside the new image and groups packages into at most 128 layers. `--previous-build` reuses the packing of `:latest` so hosts can reuse unchanged layers after the first full download. On `main`, CI uses `skopeo copy --preserve-digests` to push the rechunked OCI image to `ghcr.io/jdc-pub/tars:staging` and signs it by digest with cosign using the `COSIGN_PRIVATE_KEY` secret (and `COSIGN_PASSWORD`, if the key has one). Only after signing does CI promote that digest to `:<release>` and then `:latest`. Signatures use cosign's legacy `.sig` format, the only one podman and bootc read. Actions are pinned by commit SHA; cosign is the version cosign-installer pins. |
| `.github/dependabot.yml` | Opens weekly pull requests that bump the pinned actions. |

## Build and update

Every CI build resolves the newest Fedora compose and layered packages. To pick up layered package updates without waiting for the next Fedora compose, dispatch the workflow on `main`. Exact RPM versions are not pinned either: Fedora keeps only the latest build of each package, so such pins go stale within days. To hold one, write its full spec (`gcc-16.2.1-2.fc45`) in `packages.txt`. A floating package can pull a newer version of a package the base ships (for example `glibc-devel` needing a matching `glibc`).

The registry and `bootc rollback` are the record of what ran: `bootc status` shows the image digest and the Fedora compose, `rpm-ostree db diff` shows the packages an update changed (staged vs booted, else booted vs rollback).

On the host, `bootc-fetch-apply-updates.timer` runs `bootc upgrade` about every 8-10 hours (an hour after boot, then 8 hours after each run, plus up to 2 hours of random delay), which stages the newest `:latest`; the next reboot applies it. A drop-in (`bootc-fetch-apply-updates.service.d/50-tars-stage-only.conf`) removes upstream's `--apply`, so the timer never reboots the machine. `sudo bootc upgrade` does the same on demand. First time only: `sudo bootc switch ghcr.io/jdc-pub/tars:latest`. A new Fedora release is a one-line change to `ARG FEDORA`; hosts on `:latest` follow it, hosts on `:<release>` stay until switched.

To test a change before pushing: `sudo podman build -t localhost/tars .` (root storage, which bootc reads), then `sudo bootc switch --transport containers-storage localhost/tars`; without `--transport` bootc looks for `localhost/tars` in a registry and fails. Switch back to the registry image afterwards.

`sudo ostree admin config-diff` lists host state in `/etc` that a reinstall loses. Move configuration into `system/` or drop it. Per-host identity and secrets are expected drift and never go into `system/`, since the repo is public and every install would share them: `/etc/passwd`, `/etc/shadow`, `/etc/group`, `/etc/gshadow`, `/etc/subuid`, `/etc/subgid`, `/etc/machine-id`, `/etc/hostname`, `/etc/ssh/ssh_host_*`, NetworkManager connection profiles, and anything holding a key, token or password.

BlueBuild was tried and dropped. It pulled third-party images by tag that run as root and ship in the OS, and its scripts rewire `/opt`, wipe `/var` and rewrite rpm-ostree's base record. The plain `Containerfile` does none of that. Prefer `COPY --from=<pinned image>` over a module for anything that is not a system toolchain.

Rust lives in `~/.rustup`, pinned per project with `rust-toolchain.toml` and linked with mold via `~/.cargo/config.toml`. Kernel build tooling lives in toolbox, not in this image.

Update this file when the information in it changes during a task.

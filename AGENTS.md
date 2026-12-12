# tars

Fedora 45 COSMIC Atomic as a bootable container image, built with `bootc` from a plain `Containerfile`. Run on the host, not in a container. Has `podman`, `skopeo`, `bootc` and `sudo` from stock Atomic.

## Layout

| Path | What it holds |
| --- | --- |
| `Containerfile` | One pinned input (the base image) and one floating one (the layered packages). No third-party code in the build. Brands `/usr/lib/os-release` (`PRETTY_NAME`, `IMAGE_ID=tars`, `IMAGE_VERSION`), sets OCI labels including the git revision of the build inputs (`-dirty` if they differ from it; `digests.txt` does not count, since the base is labelled separately as `org.opencontainers.image.base.name`), and ends with `bootc container lint --fatal-warnings`, so content left in `/var` or `/run` fails the build. |
| `.containerignore` | Allowlist: only `packages.txt` and `system/` reach the build context. |
| `digests.txt` | The pinned base image digest, written by `tars os bump`. Do not hand-edit. |
| `packages.txt` | Layered RPM names, hand-edited, one per line; `#` starts a comment. They float. |
| `system/` | Overlay copied onto `/` in the image (`COPY system/ /`). Path under `system/` is the path in the image. Holds config such as `usr/lib/NetworkManager/conf.d/30-wifi-powersave.conf`. |
| `system/etc/firewalld/zones/` | `public` accepts only DHCPv6; `trusted` holds `tailscale0`. With `sshd` and `tailscaled` enabled in the image, SSH is reachable over Tailscale only. |
| `system/etc/ssh/sshd_config.d/` | sshd accepts public keys only, and only post-quantum hybrid key exchange (`mlkem768x25519-sha256`, `sntrup761x25519-sha512`); clients without them cannot connect. sshd keeps the first value it reads, so `30-pq-kex.conf` must sort before Fedora's `40-redhat-crypto-policies.conf`. |
| `system/etc/rex/device-policy.jsonc` | Rex device policy: `allow_remote_access: false`, so Rex has no network listener, built-in Tailscale or pairing, whatever flags or user drop-ins ask for. Reach it from another machine with an `ssh://` host. Rex locks every feature if the file or its directory is not root-owned or is group- or world-writable. Check with `rex server device-policy`. |
| `system/etc/yum.repos.d/rex.repo` | Rex package repo (preview channel; no stable release yet). Copied before the dnf step in the `Containerfile`, so `rex` in `packages.txt` resolves. Switch channel by editing `name` and `baseurl`. Its signing key is vendored as `system/etc/pki/rpm-gpg/RPM-GPG-KEY-rex` (fingerprint `E286 36AC 7190 5C6D DE40 C1ED FAA6 B80F 6413 07A7`), so a key change shows up as a diff. The Fedora package `Rex` (Perl) conflicts with it; `system/etc/dnf/libdnf5.conf.d/50-tars-exclude-perl-rex.conf` excludes it so dnf cannot install it. |
| `system/etc/yum.repos.d/tailscale.repo` | Tailscale's own stable repo, for releases ahead of Fedora's (1.106 added post-quantum key exchange to the tunnel). Fedora also ships `tailscale`; dnf installs whichever is newer. Signing key vendored as `system/etc/pki/rpm-gpg/RPM-GPG-KEY-tailscale` (fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`). |
| `system/usr/lib/systemd/system/*.wants/` | Units enabled in the image, as symlinks. Enable a unit by adding one here, not with `RUN systemctl enable`. |
| `system/usr/lib/sysusers.d/` | System users the image needs. A package that creates its user with `useradd` needs an entry here, or the user never reaches an installed host. |
| `system/usr/libexec/tars/sensor-log` | Stdlib-Python sensor logger run by `tars-sensor-log.service`. Writes `/var/log/tars/sensors.log`, fsynced, last 1000-2000 samples, previous three boots kept as `sensors.N.log`. Read `sensors.1.log` after a crash. |
| `manifest.txt` | Every RPM in the built image with its exact version, written by `tars os build`. A record, never an input. Commit it so `git diff` shows what an update changed. |
| `bin/tars` | Dispatcher. `tars <cmd>` runs the `tars-<cmd>` script beside it. |
| `bin/tars-os` | Image management (bump, build, deploy, update, status, changes, drift). |
| `bin/tars-git` | Runs git in this repo from any directory. |
| `bin/tars-verify` | Checks `packages.txt` and `manifest.txt` against the running system: every entry is in the manifest and installed, and the manifest equals the installed RPMs. Exits 1 on any mismatch. |
| `.github/workflows/build.yml` | CI: shellcheck on `bin/*`, and `tars os build` (which runs `bootc container lint`) on pushes to `main`, pull requests and weekly. Builds only; nothing is published. Actions are pinned by commit SHA. |

## Build and update

`tars os build` reads the base pin, then builds with `--pull=missing --no-cache --layers=false` into root's container storage. Root storage because bootc reads root's containers-storage. The base is pinned by digest, so a local copy is exact and only a missing one is pulled. No cache because the dnf layer's inputs do not change when the repos do, so a cached layer would keep old versions. The dnf step still has a `--mount=type=cache` on `/var/cache/libdnf5` so unchanged RPMs are not downloaded again; it runs with `--refresh` so metadata is never reused and floating packages still update. It then writes `manifest.txt` from `rpm -qa` of the built image, removes the image the new one replaced, and nothing else, from root's storage (bootc keeps its own copy of what it deployed; `--layers=false` leaves no intermediate images), shows what changed since the last commit in the three tracked files, and offers to commit just them. The base image's package list is cached by digest in `~/.cache/tars/`. A floating package can pull a newer version of a package the base ships (for example `glibc-devel` needing a matching `glibc`); build warns when that happens.

`tars verify` compares the repo with what is installed. After `tars os build` it reports a mismatch until the new image is deployed and booted; that is expected.

`tars os bump` moves the base pin and shows the change but does not offer to commit, since a new digest with the old manifest is a state that was never built.

The base digest is the reproducibility anchor, together with the built image and `bootc rollback`. Exact RPM versions are not pinned by default: Fedora keeps only the latest build of each package, so such pins go stale within days. To hold one, write its full spec (`gcc-16.2.1-2.fc45`) in `packages.txt`.

Fedora's dated tags are removed after about four weeks, so an old digest will eventually fail to pull. Run `tars os bump` or `tars os update` at least that often. `tars os status` prints the pin's age and warns from 21 days.

`tars os changes` runs `rpm-ostree db diff` (staged vs booted, else booted vs rollback). `tars os drift` runs `ostree admin config-diff`: anything it lists is host state that a reinstall loses. Move configuration into `system/` or drop it. Per-host identity and secrets are expected drift and never go into `system/`, since the repo is public and every install would share them: `/etc/passwd`, `/etc/shadow`, `/etc/group`, `/etc/gshadow`, `/etc/subuid`, `/etc/subgid`, `/etc/machine-id`, `/etc/hostname`, `/etc/ssh/ssh_host_*`, NetworkManager connection profiles, and anything holding a key, token or password.

`tars os deploy` runs `bootc upgrade` when the host already follows `$image` (`localhost/tars:<release>`). Otherwise, on first use or after a release change moves the tag, it runs `bootc switch --transport containers-storage $image`; without `--transport` bootc looks for `localhost/tars` in a registry and fails. Switching to the image you are already on is a no-op even if the image behind the name changed, which is why deploy upgrades in that case. To move to a registry, set `TARS_IMAGE=ghcr.io/<user>/tars:45`, build and push from Actions, and `bootc switch` to it once.

BlueBuild was tried and dropped. It pulled third-party images by tag that run as root and ship in the OS, and its scripts rewire `/opt`, wipe `/var` and rewrite rpm-ostree's base record. The plain `Containerfile` does none of that. Prefer `COPY --from=<pinned image>` over a module for anything that is not a system toolchain.

Rust lives in `~/.rustup`, pinned per project with `rust-toolchain.toml` and linked with mold via `~/.cargo/config.toml`. Kernel build tooling lives in toolbox, not in this image.

Update this file when the information in it changes during a task.

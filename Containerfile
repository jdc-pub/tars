# syntax=docker/dockerfile:1

# Fedora release. The image is pushed as :<release> and :latest.
ARG FEDORA=45
FROM quay.io/fedora-ostree-desktops/cosmic-atomic:${FEDORA}

# Repo definitions and dnf config must exist before the install below.
COPY system/etc/yum.repos.d/ /etc/yum.repos.d/
COPY system/etc/dnf/ /etc/dnf/
COPY system/etc/pki/rpm-gpg/ /etc/pki/rpm-gpg/

# The cache mount keeps downloaded RPMs between builds and stays out of the
# image, so there is no "dnf clean all". --refresh re-fetches repo metadata
# every build; without it the kept metadata would hide new versions.
# packages.txt: one name or full spec per line; "#" starts a comment. set -f
# hands entries to dnf as written, so the shell never expands them as globs;
# set +f turns globbing back on for the cleanup.
# /run and /var hold no image content (bootc container lint): dnf's own state
# goes, and package state directories are created at runtime by their units'
# StateDirectory= and CacheDirectory=.
COPY packages.txt /tmp/packages.txt
RUN --mount=type=cache,target=/var/cache/libdnf5,sharing=locked \
    set -f \
 && pkgs=$(sed 's/#.*//' /tmp/packages.txt) \
 && dnf install -y --refresh --setopt=install_weak_deps=False \
      --setopt=max_parallel_downloads=10 \
      --setopt=keepcache=1 $pkgs \
 && set +f \
 && rm -rf /tmp/packages.txt /run/dnf /var/lib/dnf /var/log/dnf5.log* \
      /var/cache/ldconfig/aux-cache \
 && rm -rf /var/lib/rex /var/lib/tailscale /var/cache/tailscale

# Files under system/ are copied onto / as-is.
COPY system/ /

# Identify the image. The base's org.opencontainers.image.version is kept, so
# "bootc status" shows the Fedora compose it was built on.
ARG FEDORA
ARG REVISION=unknown
LABEL org.opencontainers.image.title="tars" \
      org.opencontainers.image.description="Fedora COSMIC Atomic with a personal layer" \
      org.opencontainers.image.source="https://github.com/jdc-pub/tars" \
      org.opencontainers.image.revision="${REVISION}" \
      org.opencontainers.image.base.name="quay.io/fedora-ostree-desktops/cosmic-atomic:${FEDORA}"
RUN . /usr/lib/os-release \
 && sed -i -e '/^IMAGE_\(ID\|VERSION\)=/d' \
      -e "s/^PRETTY_NAME=.*/PRETTY_NAME=\"tars ${OSTREE_VERSION} (Fedora ${VARIANT})\"/" \
      /usr/lib/os-release \
 && printf 'IMAGE_ID=tars\nIMAGE_VERSION=%s\n' "${OSTREE_VERSION}" >> /usr/lib/os-release

RUN bootc container lint --fatal-warnings

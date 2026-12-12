# syntax=docker/dockerfile:1

ARG BASE
FROM ${BASE}

# Repo definitions and dnf config must exist before the install below.
COPY system/etc/yum.repos.d/ /etc/yum.repos.d/
COPY system/etc/dnf/ /etc/dnf/
COPY system/etc/pki/rpm-gpg/ /etc/pki/rpm-gpg/

# The cache mount keeps downloaded RPMs between builds and stays out of the
# image, so there is no "dnf clean all". --refresh re-fetches repo metadata
# every build; without it the kept metadata would hide new versions.
# packages.txt: one name or full spec per line; "#" starts a comment.
COPY packages.txt /tmp/packages.txt
RUN --mount=type=cache,target=/var/cache/libdnf5,sharing=locked \
    pkgs=$(sed 's/#.*//' /tmp/packages.txt) \
 && dnf install -y --refresh --setopt=install_weak_deps=False \
      --setopt=keepcache=1 $pkgs \
 && rm /tmp/packages.txt

# Files under system/ are copied onto / as-is.
COPY system/ /

RUN systemctl enable tars-sensor-log.service

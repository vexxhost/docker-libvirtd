# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# SPDX-FileCopyrightText: © 2025 VEXXHOST, Inc.
# SPDX-License-Identifier: GPL-3.0-or-later

ARG FROM=ghcr.io/vexxhost/ubuntu-cloud-archive:2026.2@sha256:ac4e238b50ca7d0542d2dff525420a34d9e10d58487ac3fc80e910b7cb33ae71

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS qemu-builder
ARG TARGETARCH
ARG QEMU_COMMIT=4dfeecf7950fd5b7f8e73240e8c58dcb380a5c48
ARG QEMU_PACKAGE_VERSION=1:10.2.1+ds-1ubuntu3.4+vexxhost1
RUN apt-get update && \
    apt-get install --no-install-recommends -y \
        build-essential \
        devscripts \
        equivs \
        git \
        quilt
WORKDIR /src/qemu
RUN git init && \
    git remote add origin https://git.launchpad.net/ubuntu/+source/qemu && \
    git fetch --depth=1 origin ${QEMU_COMMIT} && \
    git checkout --detach FETCH_HEAD && \
    mk-build-deps \
        --build-dep \
        --install \
        --remove \
        --tool 'apt-get -y --no-install-recommends' \
        debian/control
COPY patches/qemu /patches/qemu
COPY hack/build-qemu /usr/local/bin/build-qemu
RUN --network=none TARGETARCH=${TARGETARCH} QEMU_PACKAGE_VERSION=${QEMU_PACKAGE_VERSION} build-qemu

FROM ${FROM}
ARG TARGETARCH
ARG QEMU_PACKAGE_VERSION=1:10.2.1+ds-1ubuntu3.4+vexxhost1
RUN groupadd -g 42424 nova && \
    useradd -u 42424 -g 42424 -M -d /var/lib/nova -s /usr/sbin/nologin -c "Nova User" nova && \
    mkdir -p /etc/nova /var/log/nova /var/lib/nova /var/cache/nova && \
    chown -Rv nova:nova /etc/nova /var/log/nova /var/lib/nova /var/cache/nova
RUN --mount=type=bind,from=qemu-builder,source=/out,target=/qemu-debs,ro \
    if [ "${TARGETARCH}" = amd64 ]; then \
        QEMU_SYSTEM=qemu-system-x86; \
    elif [ "${TARGETARCH}" = arm64 ]; then \
        QEMU_SYSTEM=qemu-system-arm; \
    else \
        echo "Unsupported TARGETARCH: ${TARGETARCH}" >&2; \
        exit 1; \
    fi && \
    apt-get update -qq && \
    apt-get install -qq -y --no-install-recommends \
        apparmor \
        ceph-common \
        cgroup-tools \
        dmidecode \
        ebtables \
        iproute2 \
        ipxe-qemu \
        ipxe-qemu-256k-compat-efi-roms \
        kmod \
        libtpms0 \
        libvirt-clients \
        libvirt-daemon-system \
        mdevctl \
        openssh-client \
        openvswitch-switch \
        ovmf \
        pm-utils \
        qemu-block-extra \
        qemu-efi-aarch64 \
        ${QEMU_SYSTEM} \
        seabios \
        swtpm \
        swtpm-tools \
        /qemu-debs/*.deb && \
    test "$(dpkg-query -W -f='${Version}' qemu-block-extra)" = "${QEMU_PACKAGE_VERSION}" && \
    test "$(dpkg-query -W -f='${Version}' qemu-system-common)" = "${QEMU_PACKAGE_VERSION}" && \
    test "$(dpkg-query -W -f='${Version}' "${QEMU_SYSTEM}")" = "${QEMU_PACKAGE_VERSION}" && \
    if [ "${TARGETARCH}" = amd64 ]; then \
        CPU_PROPS_OUTPUT="$(qemu-system-x86_64 -display none -machine none -device max-x86_64-cpu,help 2>&1)" && \
        printf '%s\n' "${CPU_PROPS_OUTPUT}" | grep -q 'x-amd-legacy-spec-ctrl' && \
        printf '%s\n' "${CPU_PROPS_OUTPUT}" | grep -q 'x-amd-legacy-bus-lock-detect' && \
        QEMU_BIN=qemu-system-x86_64; \
    else \
        QEMU_BIN=qemu-system-aarch64; \
    fi && \
    RBD_PROBE_OUTPUT="$(timeout 5 "${QEMU_BIN}" -machine none -display none -nodefaults \
        -blockdev '{"driver":"rbd","pool":"__probe__","image":"__probe__","server":[{"host":"127.0.0.1","port":"1"}],"node-name":"rbd-probe"}' 2>&1 || true)" && \
    if printf '%s\n' "${RBD_PROBE_OUTPUT}" | grep -Eq "Unable to load block driver rbd|Unknown driver 'rbd'"; then \
        printf '%s\n' "${RBD_PROBE_OUTPUT}" >&2; \
        exit 1; \
    fi && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

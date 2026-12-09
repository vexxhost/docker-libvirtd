# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# SPDX-FileCopyrightText: © 2025 VEXXHOST, Inc.
# SPDX-License-Identifier: GPL-3.0-or-later

ARG FROM=ghcr.io/vexxhost/ubuntu-cloud-archive:2026.1@sha256:ff85229dea56ab6473b4fa6058b4b149f4e0fa06764df61643b494fdfa02390b

FROM ubuntu:24.04@sha256:168a88cc61bdd95c8f871e3903d4e0a525e340c2b28a70dadd6d1503ecc7c391 AS qemu-builder
ARG TARGETARCH
ARG QEMU_COMMIT=fbf7eb55e0814eea2a8a3cbc8eda62680935d69f
ARG QEMU_PACKAGE_VERSION=1:8.2.2+ds-0ubuntu1.20+vexxhost3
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
ARG QEMU_PACKAGE_VERSION=1:8.2.2+ds-0ubuntu1.20+vexxhost3
RUN groupadd -g 42424 nova && \
    useradd -u 42424 -g 42424 -M -d /var/lib/nova -s /usr/sbin/nologin -c "Nova User" nova && \
    mkdir -p /etc/nova /var/log/nova /var/lib/nova /var/cache/nova && \
    chown -Rv nova:nova /etc/nova /var/log/nova /var/lib/nova /var/cache/nova
RUN --mount=type=bind,from=qemu-builder,source=/out,target=/qemu-debs,ro \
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
        qemu-kvm \
        seabios \
        swtpm \
        swtpm-tools \
        /qemu-debs/*.deb && \
    test "$(dpkg-query -W -f='${Version}' qemu-block-extra)" = "${QEMU_PACKAGE_VERSION}" && \
    test "$(dpkg-query -W -f='${Version}' qemu-system-common)" = "${QEMU_PACKAGE_VERSION}" && \
    if [ "${TARGETARCH}" = amd64 ]; then \
        test "$(dpkg-query -W -f='${Version}' qemu-system-x86)" = "${QEMU_PACKAGE_VERSION}" && \
        CPU_PROPS_OUTPUT="$(qemu-system-x86_64 -display none -machine none -device max-x86_64-cpu,help 2>&1)" && \
        printf '%s\n' "${CPU_PROPS_OUTPUT}" | grep -q 'x-amd-legacy-spec-ctrl' && \
        printf '%s\n' "${CPU_PROPS_OUTPUT}" | grep -q 'x-amd-legacy-bus-lock-detect' && \
        QEMU_BIN=qemu-system-x86_64; \
    elif [ "${TARGETARCH}" = arm64 ]; then \
        test "$(dpkg-query -W -f='${Version}' qemu-system-arm)" = "${QEMU_PACKAGE_VERSION}" && \
        QEMU_BIN=qemu-system-aarch64; \
    else \
        echo "Unsupported TARGETARCH: ${TARGETARCH}" >&2; \
        exit 1; \
    fi && \
    RBD_PROBE_OUTPUT="$(timeout 5 "${QEMU_BIN}" -machine none -display none -nodefaults \
        -blockdev '{"driver":"rbd","pool":"__probe__","image":"__probe__","server":[{"host":"127.0.0.1","port":"1"}],"node-name":"rbd-probe"}' 2>&1 || true)" && \
    if printf '%s\n' "${RBD_PROBE_OUTPUT}" | grep -Eq "Unable to load block driver rbd|Unknown driver 'rbd'"; then \
        printf '%s\n' "${RBD_PROBE_OUTPUT}" >&2; \
        exit 1; \
    fi && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

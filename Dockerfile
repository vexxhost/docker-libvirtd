# syntax=docker/dockerfile:1.29@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183
# SPDX-FileCopyrightText: © 2026 VEXXHOST, Inc.
# SPDX-License-Identifier: GPL-3.0-or-later

ARG FROM=ubuntu:26.04

FROM ${FROM}
ARG TARGETARCH
RUN groupadd -g 42424 nova && \
    useradd -u 42424 -g 42424 -M -d /var/lib/nova -s /usr/sbin/nologin -c "Nova User" nova && \
    mkdir -p /etc/nova /var/log/nova /var/lib/nova /var/cache/nova && \
    chown -Rv nova:nova /etc/nova /var/log/nova /var/lib/nova /var/cache/nova
RUN if [ "${TARGETARCH}" = amd64 ]; then \
        QEMU_SYSTEM_PKG=qemu-system-x86; \
    else \
        QEMU_SYSTEM_PKG=qemu-system-arm; \
    fi && \
    apt-get update -qq && \
    apt-get install -qq -y --no-install-recommends \
        apparmor \
        ceph-common \
        cgroup-tools \
        dmidecode \
        ebtables \
        gnutls-bin \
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
        ${QEMU_SYSTEM_PKG} \
        seabios \
        swtpm \
        swtpm-tools && \
    gnutls-cli --version && \
    openssl version | grep -qE "OpenSSL 3\.[5-9]" && \
    if [ "${TARGETARCH}" = amd64 ]; then \
        RBD_PROBE_OUTPUT="$(timeout 5 qemu-system-x86_64 -display none -nodefaults \
            -blockdev '{"driver":"rbd","pool":"__probe__","image":"__probe__","server":[{"host":"127.0.0.1","port":"1"}],"node-name":"rbd-probe"}' 2>&1 || true)" && \
        if printf '%s\n' "${RBD_PROBE_OUTPUT}" | grep -Eq "Unable to load block driver rbd|Unknown driver 'rbd'"; then \
            printf '%s\n' "${RBD_PROBE_OUTPUT}" >&2; \
            exit 1; \
        fi; \
    fi && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

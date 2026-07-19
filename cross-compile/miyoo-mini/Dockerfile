# Cross-compile environment for the Miyoo Mini.
#
# This replaces union-miyoomini-toolchain's own Dockerfile, which is pinned to
# debian:buster-slim. Buster is EOL and has been removed from deb.debian.org, so
# `apt-get update` there now fails with 404s on the Release files.
#
# The toolchain itself is a self-contained buildroot tarball extracted to /opt, so
# the host distribution barely matters — we only need a shell, make, and enough of
# a userland to run the cross compiler. Bookworm is current and supported.

FROM debian:bookworm-slim
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get -y update && apt-get -y install --no-install-recommends \
	build-essential \
	ca-certificates \
	git \
	make \
	wget \
	xz-utils \
	zip \
  && rm -rf /var/lib/apt/lists/*

# v0.0.3, matching the union-miyoomini-toolchain submodule pin.
ARG TOOLCHAIN_VERSION=v0.0.3
RUN set -eu; \
	arch="$(uname -m)"; \
	if [ "$arch" = "aarch64" ]; then \
		repo=miyoomini-toolchain-buildroot-aarch64; \
	else \
		repo=miyoomini-toolchain-buildroot; \
	fi; \
	echo "fetching $repo $TOOLCHAIN_VERSION"; \
	wget -q -O /tmp/toolchain.tar.xz \
		"https://github.com/shauninman/$repo/releases/download/$TOOLCHAIN_VERSION/miyoomini-toolchain.tar.xz"; \
	tar xf /tmp/toolchain.tar.xz -C /opt; \
	rm -f /tmp/toolchain.tar.xz

ENV PATH="/opt/miyoomini-toolchain/usr/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/opt/miyoomini-toolchain/usr/arm-linux-gnueabihf/sysroot/bin"
ENV CROSS_COMPILE=/opt/miyoomini-toolchain/usr/bin/arm-linux-gnueabihf-
ENV PREFIX=/opt/miyoomini-toolchain/usr/arm-linux-gnueabihf/sysroot/usr
ENV UNION_PLATFORM=miyoomini

RUN mkdir -p /root/workspace
WORKDIR /root/workspace
CMD ["/bin/bash"]

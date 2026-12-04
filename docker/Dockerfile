# SammySaysSudo — build environment.
#
# Contains everything the stick builders and the static analysis need:
#   mk_usb_stick.py / mk_trigger.py / build_cave_blob.py / build_kernel_stage.py
#   (python3, dosfstools, exfatprogs, mtools, fdisk, util-linux, qemu-user,
#    binutils-arm-none-eabi, file)
#
# Build once:   docker build -t sammysayssudo/builder:1 docker/
# Rebuild:      docker build --no-cache -t sammysayssudo/builder:1 docker/
#
# Pinned base: bump the tag deliberately, then re-run the image verification
# in docs/PORTING.md step 0.
FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 \
      dosfstools exfatprogs mtools fdisk util-linux \
      qemu-user \
      binutils-arm-none-eabi \
      file ca-certificates unzip \
 && rm -rf /var/lib/apt/lists/*

LABEL org.opencontainers.image.title="SammySaysSudo builder" \
      org.opencontainers.image.description="Toolchain for Samsung TV USB-root stick images" \
      org.opencontainers.image.licenses="AGPL-3.0-only"

WORKDIR /src

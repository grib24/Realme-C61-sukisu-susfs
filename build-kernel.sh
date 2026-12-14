#!/bin/bash
set -e
exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"
touch .scmversion
export LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887"

make gki_defconfig

scripts/config \
  --disable IRQSOFF_TRACER \
  --disable PREEMPT_TRACER

make olddefconfig

if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

echo "=== Версия ядра: $(make LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" kernelrelease) ==="

make -j$(nproc) LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" Image

mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image "$GITHUB_WORKSPACE/output/"

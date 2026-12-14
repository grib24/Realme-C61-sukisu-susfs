#!/bin/bash
set -e
exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"
touch .scmversion
export LOCALVERSION=""

make gki_defconfig

scripts/config \
  --enable CONFIG_MODVERSIONS \
  --disable CONFIG_MODULE_SIG \
  --disable CONFIG_IRQSOFF_TRACER \
  --disable CONFIG_PREEMPT_TRACER \
  --disable CONFIG_DEBUG_INFO_BTF_MODULES \
  --disable CONFIG_LTO_CLANG_FULL \
  --enable CONFIG_LTO_CLANG_THIN

make olddefconfig

if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

make -j$(nproc) LOCALVERSION="" Image Image.gz

mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image "$GITHUB_WORKSPACE/output/"
cp arch/arm64/boot/Image.gz "$GITHUB_WORKSPACE/output/"

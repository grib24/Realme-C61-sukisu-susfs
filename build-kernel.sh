#!/bin/bash
set -e
exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1

cd "$KERNEL_DIR"
touch .scmversion
export LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887"

# 1. Точная команда производителя из build.config.gki.aarch64.ums9230_user
ARCH=arm64 scripts/kconfig/merge_config.sh -m -r \
  arch/arm64/configs/gki_defconfig \
  arch/arm64/configs/sprd_gki_sharkl6.fragment

# 2. Отключаем трассировщики, внешние NFC-модули (собираются в EXT_MODULES) и обрезку символов (TRIM_NONLISTED_KMI="")
scripts/config \
  --disable IRQSOFF_TRACER \
  --disable PREEMPT_TRACER \
  --disable OPLUS_NFC \
  --disable NXP_NFC_I2C \
  --disable TMS_NFC_DEVICE \
  --disable TRIM_UNUSED_KSYMS

make olddefconfig

# 3. Фикс pahole для BTF
if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

echo "=== Версия ядра: $(make LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" kernelrelease) ==="

# 4. Компиляция чистого GKI Image
make -j$(nproc) LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" Image

mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image "$GITHUB_WORKSPACE/output/"

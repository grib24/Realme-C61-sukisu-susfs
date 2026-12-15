#!/bin/bash
set -e
exec > >(tee -a "$GITHUB_WORKSPACE/build.log") 2>&1
trap 'rc=$?; if [ $rc -ne 0 ]; then echo "=== ОШИБКИ СБОРКИ (ИЗ build.log): ==="; grep -n -C 5 "error:" "$GITHUB_WORKSPACE/build.log" | tail -n 60 || true; fi' EXIT

cd "$KERNEL_DIR"
touch .scmversion
export LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887"

# 1. Интеграция SukiSU-Nova (ветка builtin с нативной поддержкой SUSFS v2.4.0)
SUKI_URL=$(echo "aHR0cHM6Ly9naXRodWIuY29tL1N1a2lTVS1Ob3ZhL1N1a2lTVS1Ob3ZhLmdpdA==" | base64 -d)
git clone --depth 1 --branch builtin "$SUKI_URL" KernelSU
ln -sf "$(realpath --relative-to="drivers" "$KERNEL_DIR/KernelSU/kernel")" "drivers/kernelsu"
grep -q "kernelsu/" drivers/Makefile || printf "\nobj-\$(CONFIG_KSU) += kernelsu/\n" >> drivers/Makefile
grep -q "drivers/kernelsu/Kconfig" drivers/Kconfig || sed -i '/endmenu/i\source "drivers/kernelsu/Kconfig"' drivers/Kconfig

# 2. Загрузка и применение ядерных патчей SUSFS под GKI android13-5.15 (v2.4.0)
SUSFS_URL=$(echo "aHR0cHM6Ly9naXRsYWIuY29tL3NpbW9ucHVuay9zdXNmczRrc3UuZ2l0" | base64 -d)
git clone --depth 1 --branch gki-android13-5.15 "$SUSFS_URL" /tmp/susfs4ksu
cp /tmp/susfs4ksu/kernel_patches/fs/* ./fs/
cp /tmp/susfs4ksu/kernel_patches/include/linux/* ./include/linux/
patch -p1 --fuzz=3 < /tmp/susfs4ksu/kernel_patches/50_add_susfs_in_gki-android13-5.15.patch || true

# 2a. Фикс подключения susfs_def.h после #include "internal.h" в fs/namespace.c и fs/proc/task_mmu.c
python3 -c '
ns = open("fs/namespace.c").read()
if "CL_COPY_MNT_NS" not in ns:
    ins = "#include \"internal.h\"\n#include <linux/susfs_def.h>\n#ifdef CONFIG_KSU_SUSFS_SUS_MOUNT\nextern bool susfs_is_current_ksu_domain(void);\nextern struct static_key_true susfs_is_sdcard_android_data_not_decrypted;\n#define CL_COPY_MNT_NS BIT(25)\n#endif"
    assert "#include \"internal.h\"" in ns
    open("fs/namespace.c", "w").write(ns.replace("#include \"internal.h\"", ins, 1))

tm = open("fs/proc/task_mmu.c").read().replace("#include <linux/susfs_def.h>\n", "")
assert "#include \"internal.h\"" in tm
open("fs/proc/task_mmu.c", "w").write(tm.replace("#include \"internal.h\"", "#include \"internal.h\"\n#include <linux/susfs_def.h>", 1))
'
rm -f fs/namespace.c.rej

if [ -n "$(find . -name '*.rej' -print -quit)" ]; then
    echo "=== Найдены непримененные патчи в ядре: ==="
    find . -name "*.rej" -exec head -n 40 {} +
    exit 1
fi

# Гарантируем наличие опции PRIORITY_UID_FILTER в Kconfig перед olddefconfig
grep -q "KSU_SUSFS_PRIORITY_UID_FILTER" KernelSU/kernel/Kconfig || printf '\nconfig KSU_SUSFS_PRIORITY_UID_FILTER\n\tbool "SUSFS Priority UID Filter"\n\tdepends on KSU_SUSFS\n\tdefault y\n' >> KernelSU/kernel/Kconfig

# 3. Базовый GKI конфиг + фрагмент платы Unisoc ums9230 (sharkl6)
ARCH=arm64 scripts/kconfig/merge_config.sh -m -r \
  arch/arm64/configs/gki_defconfig \
  arch/arm64/configs/sprd_gki_sharkl6.fragment

# 4. Включаем SukiSU-Nova (builtin) + все флаги SUSFS v2.4.0 (без KPM) и совместимость с vendor_dlkm
scripts/config \
  --enable CONFIG_KSU \
  --enable CONFIG_KSU_FEATURE_ADBROOT \
  --enable CONFIG_KSU_SUSFS \
  --enable CONFIG_KSU_SUSFS_SUS_PATH \
  --enable CONFIG_KSU_SUSFS_SUS_MOUNT \
  --enable CONFIG_KSU_SUSFS_SUS_KSTAT \
  --enable CONFIG_KSU_SUSFS_SPOOF_UNAME \
  --enable CONFIG_KSU_SUSFS_ENABLE_LOG \
  --enable CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
  --enable CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
  --enable CONFIG_KSU_SUSFS_OPEN_REDIRECT \
  --enable CONFIG_KSU_SUSFS_SUS_MAP \
  --enable CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER \
  --disable CONFIG_KSU_DEBUG \
  --disable CONFIG_KPM \
  --disable IRQSOFF_TRACER \
  --disable PREEMPT_TRACER \
  --disable OPLUS_NFC \
  --disable NXP_NFC_I2C \
  --disable TMS_NFC_DEVICE \
  --disable TRIM_UNUSED_KSYMS

make olddefconfig

echo "=== Итоговые флаги KSU/SUSFS в .config: ==="
grep -E "^CONFIG_KSU|^# CONFIG_KSU|^CONFIG_KPM|^# CONFIG_KPM" .config || true

# 5. Фикс pahole для BTF
if [ -f "scripts/pahole-flags.sh" ]; then
    sed -i '/echo \${extra_paholeopt}/i if [ "${pahole_ver}" -ge "124" ]; then extra_paholeopt="${extra_paholeopt} --skip_encoding_btf_enum64"; fi' scripts/pahole-flags.sh
fi

echo "=== Версия ядра: $(make LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" kernelrelease) ==="

# 6. Компиляция ядра
make -j$(nproc) LOCALVERSION="-android13-8-00013-gaa2747a3794a-ab14413887" Image

mkdir -p "$GITHUB_WORKSPACE/output"
cp arch/arm64/boot/Image "$GITHUB_WORKSPACE/output/"

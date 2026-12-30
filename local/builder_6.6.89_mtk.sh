#!/bin/bash
set -e

# ===== 获取脚本目录 =====
WORKDIR="$(cd "$(dirname "$0")" && pwd)"
SCRIPT_DIR="$(cd "$WORKDIR/.." && pwd)"
if [[ -n "${PLC110_KERNEL_SRC:-}" ]]; then
  PLC110_KERNEL_SRC=$(git -C "$PLC110_KERNEL_SRC" rev-parse --show-toplevel)
  if [[ ! -f "$PLC110_KERNEL_SRC/arch/arm64/configs/gki_defconfig" ||
        "$PLC110_KERNEL_SRC/" == "$WORKDIR/kernel_workspace/"* ]]; then
    echo "错误：请指定构建临时目录以外的 PLC110 内核 Git 工作树" >&2
    exit 1
  fi
fi
cd "$WORKDIR"

# ===== 设置自定义参数 =====
echo "===== 欧加真MT6991通用6.6.89 A15 OKI内核本地编译脚本 By Coolapk@cctv18 ====="
echo ">>> 读取用户配置..."
MANIFEST=${MANIFEST:-oppo+oplus+realme}
read -p "请输入自定义内核后缀（默认：android15-8-g29d86c5fc9dd-abogki428889875-4k）: " CUSTOM_SUFFIX
CUSTOM_SUFFIX=${CUSTOM_SUFFIX:-android15-8-g29d86c5fc9dd-abogki428889875-4k}
if [[ ! "$CUSTOM_SUFFIX" =~ ^[A-Za-z0-9._+-]+$ ]]; then
  bad=$(printf '%s' "$CUSTOM_SUFFIX" | grep -o '[^A-Za-z0-9._+-]' | head -n1)
  echo "错误：内核后缀只能包含半角字母、数字、点、下划线、加号、减号（发现非法字符：${bad:-未知}）" >&2
  exit 1
fi
if [[ ${#CUSTOM_SUFFIX} -gt 56 ]]; then
  echo "错误：内核后缀过长（${#CUSTOM_SUFFIX}），UTS_RELEASE 最大 64 字符" >&2
  exit 1
fi
read -p "是否启用susfs？(y/n，默认：y): " APPLY_SUSFS
APPLY_SUSFS=${APPLY_SUSFS:-y}
read -p "是否启用 hmbird 调度类？(y/n，默认：y，n=纯 EEVDF): " APPLY_HMBIRD
APPLY_HMBIRD=${APPLY_HMBIRD:-y}
read -p "是否启用 KPM？(y-启用 KpatchNext独立kpm实现, n-关闭kpm，默认：n): " USE_PATCH_LINUX
USE_PATCH_LINUX=${USE_PATCH_LINUX:-n}
read -p "一键伪装 /proc/version（贴入原厂 cat /proc/version 输出，留空跳过）: " SPOOF_VERSION

read -p "KSU分支版本(r=BakaSU, y=SukiSU Ultra, n=KernelSU Next, k=KSU, l=lkm模式(无内置KSU), 默认：r): " KSU_BRANCH
KSU_BRANCH=${KSU_BRANCH:-r}
read -p "是否应用 lz4 1.10.0 & zstd 1.5.7 补丁？(y/n，默认：y): " APPLY_LZ4
APPLY_LZ4=${APPLY_LZ4:-y}
read -p "是否应用 lz4kd 补丁？(y/n，默认：n): " APPLY_LZ4KD
APPLY_LZ4KD=${APPLY_LZ4KD:-n}
read -p "是否启用网络功能增强优化配置？(y/n，默认：n): " APPLY_BETTERNET
APPLY_BETTERNET=${APPLY_BETTERNET:-n}
read -p "是否添加 BBR 等一系列拥塞控制算法？(y添加/n禁用/d默认，默认：n): " APPLY_BBR
APPLY_BBR=${APPLY_BBR:-n}
read -p "是否添加 Droidspaces 容器支持？(n禁用/s标准/e扩展，默认：n): " APPLY_DROIDSPACES
APPLY_DROIDSPACES=${APPLY_DROIDSPACES:-n}
read -p "是否启用ADIOS调度器？(y/n，默认：y): " APPLY_ADIOS
APPLY_ADIOS=${APPLY_ADIOS:-y}
read -p "是否启用Re-Kernel？(y/n，默认：n): " APPLY_REKERNEL
APPLY_REKERNEL=${APPLY_REKERNEL:-n}
read -p "是否启用内核级基带保护？(y/n，默认：y): " APPLY_BBG
APPLY_BBG=${APPLY_BBG:-y}

if [[ "$KSU_BRANCH" == "y" || "$KSU_BRANCH" == "Y" ]]; then
  KSU_TYPE="SukiSU Ultra"
elif [[ "$KSU_BRANCH" == "r" || "$KSU_BRANCH" == "R" ]]; then
  KSU_TYPE="BakaSU"
elif [[ "$KSU_BRANCH" == "n" || "$KSU_BRANCH" == "N" ]]; then
  KSU_TYPE="KernelSU Next"
elif [[ "$KSU_BRANCH" == "k" || "$KSU_BRANCH" == "K" ]]; then
  KSU_TYPE="KernelSU"
else
  KSU_TYPE="no KSU"
fi

echo
echo "===== 配置信息 ====="
echo "适用机型: $MANIFEST"
echo "自定义内核后缀: -$CUSTOM_SUFFIX"
echo "KSU分支版本: $KSU_TYPE"
echo "启用susfs: $APPLY_SUSFS"
echo "启用 KPM: $USE_PATCH_LINUX"
echo "应用 lz4&zstd 补丁: $APPLY_LZ4"
echo "应用 lz4kd 补丁: $APPLY_LZ4KD"
echo "应用网络功能增强优化配置: $APPLY_BETTERNET"
echo "应用 BBR 等算法: $APPLY_BBR"
echo "应用 Droidspaces 容器支持: $APPLY_DROIDSPACES"
echo "启用ADIOS调度器: $APPLY_ADIOS"
echo "启用Re-Kernel: $APPLY_REKERNEL"
echo "启用内核级基带保护: $APPLY_BBG"
echo "===================="
echo

# ===== 功能校验开关（供 scripts/verify-config.sh 使用）=====
FEATURE_KSU=0
case "$KSU_BRANCH" in
  [yYrRnNkK]) FEATURE_KSU=1 ;;
esac
FEATURE_SUSFS=0
if [[ "$FEATURE_KSU" == "1" && "$APPLY_SUSFS" == [yY] ]]; then
  FEATURE_SUSFS=1
fi
FEATURE_LZ4KD=0
[[ "$APPLY_LZ4KD" == [yY] ]] && FEATURE_LZ4KD=1
FEATURE_BETTERNET=0
[[ "$APPLY_BETTERNET" == [yY] ]] && FEATURE_BETTERNET=1
FEATURE_BBR=0
case "$APPLY_BBR" in
  [yY]) FEATURE_BBR=1 ;;
  [dD]) FEATURE_BBR=default ;;
esac
FEATURE_DROIDSPACES=0
case "$APPLY_DROIDSPACES" in
  [sS]) FEATURE_DROIDSPACES=standard ;;
  [eE]) FEATURE_DROIDSPACES=extend ;;
esac
FEATURE_ADIOS=0
[[ "$APPLY_ADIOS" == [yY] ]] && FEATURE_ADIOS=1
FEATURE_REKERNEL=0
[[ "$APPLY_REKERNEL" == [yY] ]] && FEATURE_REKERNEL=1
FEATURE_BBG=0
[[ "$APPLY_BBG" == [yY] ]] && FEATURE_BBG=1
FEATURE_HMBIRD=1
[[ "$APPLY_HMBIRD" == [nN] ]] && FEATURE_HMBIRD=0
export FEATURE_KSU FEATURE_SUSFS FEATURE_LZ4KD FEATURE_BETTERNET FEATURE_BBR
export FEATURE_DROIDSPACES FEATURE_ADIOS FEATURE_REKERNEL FEATURE_BBG FEATURE_HMBIRD
export VERIFY_SOURCE_DEFAULTS=1

# ===== 创建工作目录 =====
cd "$WORKDIR"

# ===== 安装构建依赖 =====
echo ">>> 安装构建依赖..."
# Function to run a command with sudo if not already root
SU() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# Apply a fail-fast patch, but tolerate the case where the kernel source
# already contains the same change (marker present).
apply_patch_or_skip() {
    local patch_file=$1 marker_file=$2 marker=$3
    if patch -p1 -N --dry-run -F 3 < "$patch_file" >/dev/null 2>&1; then
        patch -p1 -N -F 3 < "$patch_file"
    elif grep -q "$marker" "$marker_file" 2>/dev/null; then
        echo ">>> $(basename "$patch_file") 已应用，跳过"
    else
        echo ">>> 错误：$(basename "$patch_file") 无法应用，且未检测到已应用标记" >&2
        patch -p1 -N --dry-run -F 3 < "$patch_file" >&2 || true
        exit 1
    fi
}

SU apt-mark hold firefox libc-bin man-db || true
SU rm -rf /var/lib/man-db/auto-update
SU apt-get update
SU apt-get install --no-install-recommends -y curl wget patch bison flex clang binutils dwarves git lld pahole zip perl make gcc python3 python-is-python3 bc libssl-dev libelf-dev cpio xz-utils tar unzip
SU rm -rf ./llvm.sh && wget --timeout=60 --tries=3 https://apt.llvm.org/llvm.sh && chmod +x llvm.sh
SU ./llvm.sh 18 all

# ===== 本地 ccache =====
case "$(uname -m)" in
  x86_64|amd64) CCACHE_BIN="$SCRIPT_DIR/lib/ccache-x86-64" ;;
  aarch64|arm64) CCACHE_BIN="$SCRIPT_DIR/lib/ccache-arm64" ;;
  *) CCACHE_BIN="" ;;
esac
if [[ -n "$CCACHE_BIN" && -x "$CCACHE_BIN" ]]; then
  if "$CCACHE_BIN" --version >/dev/null 2>&1; then
    mkdir -p "$WORKDIR/ccache-bin"
    ln -sf "$CCACHE_BIN" "$WORKDIR/ccache-bin/clang"
    export PATH="$WORKDIR/ccache-bin:$PATH"
    export CCACHE_DIR="$WORKDIR/.ccache"
    export CCACHE_MAXSIZE=5G
    "$CCACHE_BIN" -M 5G >/dev/null 2>&1 || true
    echo ">>> 使用本地 ccache: $CCACHE_BIN"
  else
    echo ">>> 本地 ccache 二进制无法运行，跳过 ccache（不影响构建）"
  fi
fi

# ===== 初始化仓库 =====
echo ">>> 初始化仓库..."
rm -rf kernel_workspace
mkdir kernel_workspace
cd kernel_workspace
if [[ -n "${PLC110_KERNEL_SRC:-}" ]]; then
  # 只在副本上应用构建补丁，包含已跟踪文件的暂存和未暂存修改。
  git clone --local "$PLC110_KERNEL_SRC" common
  git -C "$PLC110_KERNEL_SRC" diff --binary HEAD -- > local-kernel.patch
  if [[ -s local-kernel.patch ]]; then
    git -C common apply ../local-kernel.patch
  fi
else
  git clone --depth=1 https://github.com/Alhkxsj/android_kernel_oneplus_mt6991 -b oneplus/mt6991_v_15.0.2_ace5_ultra_6.6.89 common
fi
echo ">>> 初始化仓库完成"

# ===== 清除 abi 文件、替换版本后缀 =====
echo ">>> 正在清除 ABI 文件并设置版本后缀..."
rm common/android/abi_gki_protected_exports_* || true

# 当前源码的 setlocalversion 末行直接拼接 KERNELVERSION/config_localversion，
# 不再使用 $res 变量；版本后缀只通过 CONFIG_LOCALVERSION 注入。
SU sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-'${CUSTOM_SUFFIX}'"/' ./common/arch/arm64/configs/gki_defconfig
sed -i 's/${scm_version}//' ./common/scripts/setlocalversion
echo "CONFIG_LOCALVERSION_AUTO=n" >> ./common/arch/arm64/configs/gki_defconfig

# ===== 拉取 KSU 并设置版本号 =====
if [[ $KSU_BRANCH == [yYrR] ]]; then
  echo ">>> 拉取 BakaSU 并设置版本（由于SukiSU长期未维护无法正常编译，且BakaSU兼容sukisu管理器，故SukiSU源码仓库已重定向为bakasu）..."
  curl -fLSs --retry 3 --retry-delay 2 "https://raw.githubusercontent.com/Baka-SU/BakaSU/main/kernel/setup.sh" | bash -s main
  echo 'CONFIG_KSU_FULL_NAME_FORMAT="%TAG_NAME%-%COMMIT_SHA%@cctv18"' >> ./common/arch/arm64/configs/gki_defconfig
elif [[ "$KSU_BRANCH" == "n" || "$KSU_BRANCH" == "N" ]]; then
  echo ">>> 拉取 KernelSU Next 并设置版本..."
  curl -fLSs --retry 3 --retry-delay 2 "https://raw.githubusercontent.com/pershoot/KernelSU-Next/refs/heads/dev-susfs/kernel/setup.sh" | bash -s dev-susfs
  cd KernelSU-Next
  KSU_VERSION=$(git rev-list --count HEAD 2>/dev/null || echo 0)
  if [[ ! "$KSU_VERSION" =~ ^[0-9]+$ || "$KSU_VERSION" -eq 0 ]]; then
    KSU_VERSION=114514
  else
    KSU_VERSION=$((KSU_VERSION + 30000))
  fi
  KSU_GIT_TAG=$(git describe --tags --abbrev=0 2>/dev/null || echo v0.0.1)
  rm -rf .git
  sed -i "s|KSU_VERSION_FALLBACK := 1|KSU_VERSION_FALLBACK := $KSU_VERSION|g" kernel/Kbuild
  sed -i "s|KSU_VERSION_TAG_FALLBACK := v0.0.1|KSU_VERSION_TAG_FALLBACK := $KSU_GIT_TAG|g" kernel/Kbuild
  #为KernelSU Next添加WildKSU管理器支持
  cd ../common/drivers/kernelsu
  cp "$SCRIPT_DIR/other_patch/apk_sign.patch" .
  patch -p2 -N -F 3 < apk_sign.patch || true
elif [[ "$KSU_BRANCH" == "k" || "$KSU_BRANCH" == "K" ]]; then
  echo "正在配置原版 KernelSU (tiann/KernelSU)..."
  curl -fLSs --retry 3 --retry-delay 2 "https://raw.githubusercontent.com/tiann/KernelSU/refs/heads/main/kernel/setup.sh" | bash -s main
  cd ./KernelSU
  KSU_VERSION=$(git rev-list --count HEAD 2>/dev/null || echo 0)
  if [[ ! "$KSU_VERSION" =~ ^[0-9]+$ || "$KSU_VERSION" -eq 0 ]]; then
    KSU_VERSION=114514
  else
    KSU_VERSION=$((KSU_VERSION + 30000))
  fi
  sed -i "s/DKSU_VERSION=16/DKSU_VERSION=${KSU_VERSION}/" kernel/Kbuild
else
  echo "已选择无内置KernelSU模式，跳过配置..."
fi

# ===== 克隆补丁仓库&应用 SUSFS 补丁 =====
cd "$WORKDIR/kernel_workspace"
echo ">>> 应用 SUSFS&hook 补丁..."
if [[ "$APPLY_SUSFS" == [yY] && "$FEATURE_KSU" == "1" ]]; then
  echo ">>> 克隆补丁仓库..."
  git clone --depth=1 https://github.com/cctv18/susfs4oki.git susfs4ksu -b oki-android15-6.6
  cp "$SCRIPT_DIR/other_patch/69_hide_stuff.patch" ./common/69_hide_stuff.patch
  cp ./susfs4ksu/kernel_patches/50_add_susfs_in_gki-android15-6.6.patch ./common/
  cp ./susfs4ksu/kernel_patches/fs/* ./common/fs/
  cp ./susfs4ksu/kernel_patches/include/linux/* ./common/include/linux/
  cd ./common
  patch -p1 -N -F 3 < 50_add_susfs_in_gki-android15-6.6.patch || true
  patch -p1 -N -F 3 < 69_hide_stuff.patch || true
else
  echo ">>> 未开启susfs，跳过susfs补丁配置..."
fi
cd "$WORKDIR/kernel_workspace"
if [[ "$KSU_BRANCH" == [kK] && "$APPLY_SUSFS" == [yY] ]]; then
  cp ./susfs4ksu/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch ./KernelSU/
  cd ./KernelSU
  patch -p1 -N -F 3 < 10_enable_susfs_for_ksu.patch || true
fi
cd "$WORKDIR/kernel_workspace"

# ===== 应用 LZ4 & ZSTD 补丁 =====
if [[ "$APPLY_LZ4" == "y" || "$APPLY_LZ4" == "Y" ]]; then
  echo ">>> 正在添加lz4 1.10.0 & zstd 1.5.7补丁..."
  cp "$SCRIPT_DIR/zram_patch/001-lz4.patch" ./common/
  cp "$SCRIPT_DIR/zram_patch/001-lz4-clearMake.patch" ./common/
  cp "$SCRIPT_DIR/zram_patch/lz4armv8.S" ./common/lib
  cp "$SCRIPT_DIR/zram_patch/002-zstd.patch" ./common/
  cd "$WORKDIR/kernel_workspace/common"
  git apply -p1 < 001-lz4.patch || true
  git apply -p1 < 001-lz4-clearMake.patch || true
  patch -p1 -N -F 3 < 002-zstd.patch || true
  cd "$WORKDIR/kernel_workspace"
else
  echo ">>> 跳过 LZ4&ZSTD 补丁..."
  cd "$WORKDIR/kernel_workspace"
fi

# ===== 应用 LZ4KD 补丁 =====
if [[ "$APPLY_LZ4KD" == "y" || "$APPLY_LZ4KD" == "Y" ]]; then
  echo ">>> 应用 LZ4KD 补丁..."
  if [ ! -d "SukiSU_patch" ]; then
    git clone --depth=1 https://github.com/ShirkNeko/SukiSU_patch.git
  fi
  cp -r ./SukiSU_patch/other/zram/lz4k/include/linux/* ./common/include/linux/
  cp -r ./SukiSU_patch/other/zram/lz4k/lib/* ./common/lib
  cp -r ./SukiSU_patch/other/zram/lz4k/crypto/* ./common/crypto
  cp ./SukiSU_patch/other/zram/zram_patch/6.6/lz4kd.patch ./common/
  cd "$WORKDIR/kernel_workspace/common"
  patch -p1 -N -F 3 < lz4kd.patch || true
  cd "$WORKDIR/kernel_workspace"
else
  echo ">>> 跳过 LZ4KD 补丁..."
  cd "$WORKDIR/kernel_workspace"
fi

# ===== 添加 defconfig 配置项 =====
echo ">>> 添加 defconfig 配置项..."
DEFCONFIG_FILE=./common/arch/arm64/configs/gki_defconfig

# 写入通用 SUSFS/KSU 配置
if [[ "$FEATURE_KSU" == "1" ]]; then
  echo "CONFIG_KSU=y" >> "$DEFCONFIG_FILE"
else
  echo "CONFIG_KSU=n" >> "$DEFCONFIG_FILE"
fi
if [[ "$APPLY_SUSFS" == [yY] && "$FEATURE_KSU" == "1" ]]; then
  echo "CONFIG_KSU_SUSFS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_HAS_MAGIC_MOUNT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SUS_PATH=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SUS_MOUNT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_AUTO_ADD_SUS_KSU_DEFAULT_MOUNT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_AUTO_ADD_SUS_BIND_MOUNT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SUS_KSTAT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_AUTO_ADD_TRY_UMOUNT_FOR_BIND_MOUNT=n" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SPOOF_UNAME=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_ENABLE_LOG=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_OPEN_REDIRECT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_KSU_SUSFS_SUS_MAP=y" >> "$DEFCONFIG_FILE"
else
  echo "CONFIG_KSU_SUSFS=n" >> "$DEFCONFIG_FILE"
fi
#添加对 Mountify (backslashxx/mountify) 模块的支持
echo "CONFIG_TMPFS_XATTR=y" >> "$DEFCONFIG_FILE"
echo "CONFIG_TMPFS_POSIX_ACL=y" >> "$DEFCONFIG_FILE"

# 开启O2编译优化配置
echo "CONFIG_CC_OPTIMIZE_FOR_PERFORMANCE=y" >> "$DEFCONFIG_FILE"
#跳过将uapi标准头安装到 usr/include 目录的不必要操作，节省编译时间
echo "CONFIG_HEADERS_INSTALL=n" >> "$DEFCONFIG_FILE"

# 仅在启用了 LZ4KD 补丁时添加相关算法支持
if [[ "$APPLY_LZ4KD" == "y" || "$APPLY_LZ4KD" == "Y" ]]; then
  cat >> "$DEFCONFIG_FILE" <<EOF
CONFIG_ZSMALLOC=y
CONFIG_CRYPTO_LZ4HC=y
CONFIG_CRYPTO_LZ4K=y
CONFIG_CRYPTO_LZ4KD=y
CONFIG_CRYPTO_842=y
EOF

fi

# ===== 启用网络功能增强优化配置 =====
if [[ "$APPLY_BETTERNET" == "y" || "$APPLY_BETTERNET" == "Y" ]]; then
  echo ">>> 正在启用网络功能增强优化配置..."
  echo "CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_SET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_MAX=65534" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_IP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_IPMAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_PORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPMARK=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORTIP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORTNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPMAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_MAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETPORTNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETPORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETIFACE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_LIST_SET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP6_NF_NAT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP6_NF_TARGET_MASQUERADE=y" >> "$DEFCONFIG_FILE"
  #由于部分机型的vintf兼容性检测规则，在开启CONFIG_IP6_NF_NAT后开机会出现"您的设备内部出现了问题。请联系您的设备制造商了解详情。"的提示，故添加一个配置修复补丁，在编译内核时隐藏CONFIG_IP6_NF_NAT=y但不影响对应功能编译
  cd common
  cp "$SCRIPT_DIR/other_patch/config.patch" .
  patch -p1 -N -F 3 < config.patch || true
  cd ..
fi

# ===== 添加 BBR 等一系列拥塞控制算法 =====
if [[ "$APPLY_BBR" == "y" || "$APPLY_BBR" == "Y" || "$APPLY_BBR" == "d" || "$APPLY_BBR" == "D" ]]; then
  echo ">>> 正在添加 BBR 等一系列拥塞控制算法..."
  echo "CONFIG_TCP_CONG_ADVANCED=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_BBR=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_CUBIC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_VEGAS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_NV=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_WESTWOOD=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_HTCP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TCP_CONG_BRUTAL=y" >> "$DEFCONFIG_FILE"
  if [[ "$APPLY_BBR" == "d" || "$APPLY_BBR" == "D" ]]; then
    echo "CONFIG_DEFAULT_BBR=y" >> "$DEFCONFIG_FILE"
  else
    echo "CONFIG_DEFAULT_CUBIC=y" >> "$DEFCONFIG_FILE"
  fi
else
  # 源码 gki_defconfig 默认已开 BBR；显式关闭以匹配“禁用”选项
  echo "CONFIG_TCP_CONG_BBR=n" >> "$DEFCONFIG_FILE"
  echo "CONFIG_DEFAULT_CUBIC=y" >> "$DEFCONFIG_FILE"
fi

# ===== 启用 Droidspaces 容器支持 =====
if [[ "$APPLY_DROIDSPACES" == [sSeE] ]]; then
  echo ">>> 正在添加 Droidspaces 容器支持..."
  # 开启 Droidspaces 容器所需内核支持
  echo "CONFIG_PID_NS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IPC_NS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_USER_NS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_SYSVIPC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_DEVTMPFS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NAMESPACES=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_POSIX_MQUEUE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_TARGET_LOG=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_MATCH_RECENT=y" >> "$DEFCONFIG_FILE"
  # 开启 NTSync
  echo "CONFIG_NTSYNC=y" >> "$DEFCONFIG_FILE"
  # 容器网络：macvlan 虚拟网卡
  echo "CONFIG_MACVLAN=y" >> "$DEFCONFIG_FILE"
  # 前台调度：UNIX socket 反查持有进程 + /proc/<pid>/task/<tid>/children
  echo "CONFIG_UNIX_DIAG=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_PROC_CHILDREN=y" >> "$DEFCONFIG_FILE"
  # 容器 CPU 限制（cgroup v2 cpu.max / cpu.weight），依赖 FAIR_GROUP_SCHED
  echo "CONFIG_FAIR_GROUP_SCHED=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_CFS_BANDWIDTH=y" >> "$DEFCONFIG_FILE"
  # 容器进程数限制（cgroup v2 pids.max）
  # 容器内存限制走默认已开启的 CONFIG_MEMCG（memory.max / memory.low），无需额外配置
  echo "CONFIG_CGROUP_PIDS=y" >> "$DEFCONFIG_FILE"
  cd common
  # SYSVIPC kABI 已在内核源码中修复（task_struct 的 KABI reserve 3/4/5），
  # 无需再打 fix_sysvipc_kabi_6_7_8.patch。
  # 修补 oplus_bsp_midas 行为，避免开机崩溃
  # USER_NS 下命名空间内进程 find_task_by_vpid 返回 NULL，oplus_bsp_midas
  # 未判空直接解引用。此补丁返回 ghost task 兜底，是 USER_NS 能开机的前提
  cp "$SCRIPT_DIR/droidspaces_patch/fix_oplus_bsp_midas.patch" .
  apply_patch_or_skip fix_oplus_bsp_midas.patch kernel/pid.c ghost_task_ready
  # 应用 NTSync 补丁
  cp "$SCRIPT_DIR/droidspaces_patch/ntsync_base.patch" .
  cp "$SCRIPT_DIR/droidspaces_patch/ntsync_compat_android15-6.6.patch" .
  patch -p1 -N -F 3 < ntsync_base.patch || true
  patch -p1 -N -F 3 < ntsync_compat_android15-6.6.patch || true
  # CPU、PID、devices 和桥接过滤的 KABI 适配已集成到内核源码。
  if ! grep -q 'CGROUP_PRIVATE_CONTROLLERS' include/linux/cgroup-defs.h ||
     ! grep -q 'SKB_EXT_BRIDGE_PRIVATE' include/linux/skbuff.h; then
    echo "错误：请使用包含 devices 和 br_netfilter KABI 修复的 PLC110 内核源码" >&2
    exit 1
  fi
  cd ..
  # ===== 容器网络与文件系统扩展（QEMU 实测通过）=====
  # 以下配置均不改变 task_group/css_set/cgroup/cgroup_root 的 KMI 布局
  echo "CONFIG_BRIDGE_VLAN_FILTERING=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_VXLAN=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IPVLAN=y" >> "$DEFCONFIG_FILE"
  # nftables（Docker / nft 防火墙）
  echo "CONFIG_NF_TABLES=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NF_TABLES_INET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NF_TABLES_IPV4=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NF_TABLES_IPV6=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NF_TABLES_ARP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NF_TABLES_NETDEV=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_CT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_MASQ=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_NAT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_REDIR=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_REJECT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_NUMGEN=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_FWD_NETDEV=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_FIB_IPV4=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NFT_FIB_IPV6=y" >> "$DEFCONFIG_FILE"
  # IPVS（Docker Swarm / kube-proxy）
  echo "CONFIG_IP_VS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_RR=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_WRR=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_LC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_PROTO_TCP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_PROTO_UDP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_NFCT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_VS_IPV6=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_MATCH_IPVS=y" >> "$DEFCONFIG_FILE"
  # ipset（UFW / Fail2ban；不依赖 better_net 开关）
  echo "CONFIG_NETFILTER_XT_SET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_MAX=65534" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_IP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_IPMAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_BITMAP_PORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPMARK=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORTIP=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPPORTNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_IPMAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_MAC=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETPORTNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETNET=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETPORT=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_HASH_NETIFACE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_IP_SET_LIST_SET=y" >> "$DEFCONFIG_FILE"
  # 固件压缩加载（Droidspaces 非 GKI 清单）
  echo "CONFIG_FW_LOADER_COMPRESS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_FW_LOADER_COMPRESS_XZ=y" >> "$DEFCONFIG_FILE"
  # SCTP
  echo "CONFIG_IP_SCTP=y" >> "$DEFCONFIG_FILE"
  # tmpfs xattr/ACL（NixOS 等）
  echo "CONFIG_TMPFS_POSIX_ACL=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_TMPFS_XATTR=y" >> "$DEFCONFIG_FILE"
  # 容器存储驱动（可选）
  echo "CONFIG_XFS_FS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_BTRFS_FS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_DM_THIN_PROVISIONING=y" >> "$DEFCONFIG_FILE"
  # v1 devices 控制器和 v2 设备 BPF 可并用。桥接流量默认经过 Netfilter。
  echo "CONFIG_CGROUP_DEVICE=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_BRIDGE_NETFILTER=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_NETFILTER_XT_MATCH_PHYSDEV=y" >> "$DEFCONFIG_FILE"
  if [[ "$APPLY_DROIDSPACES" == [eE] ]]; then
    echo "正在启用容器环境扩展支持..."
    # 开启虚拟 HCI 设备支持
    echo "CONFIG_BT_HCIVHCI=y" >> "$DEFCONFIG_FILE"
    # 开启 systemd-coredump 支持
    echo "CONFIG_STATIC_USERMODEHELPER=n" >> "$DEFCONFIG_FILE"
    # 添加 Lindroid EVDI DRM 驱动
    echo "CONFIG_DRM_LINDROID_EVDI=y" >> "$DEFCONFIG_FILE"
    cd common
    cp "$SCRIPT_DIR/droidspaces_patch/evdi_drm.patch" .
    patch -p1 -N -F 3 < evdi_drm.patch || true
    cd ..
  fi
fi

# ===== 调度器：hmbird / 纯 EEVDF =====
if [[ "$APPLY_HMBIRD" == [yY] ]]; then
  echo "CONFIG_HMBIRD_SCHED=y" >> "$DEFCONFIG_FILE"
else
  # 关闭 hmbird 后 core.c/msm_drv.c 中的调用都在 #ifdef 内，自动回到 EEVDF
  echo "CONFIG_HMBIRD_SCHED=n" >> "$DEFCONFIG_FILE"
fi

# ===== 启用ADIOS调度器 =====
if [[ "$APPLY_ADIOS" == "y" || "$APPLY_ADIOS" == "Y" ]]; then
  echo ">>> 正在启用ADIOS调度器..."
  echo "CONFIG_MQ_IOSCHED_ADIOS=y" >> "$DEFCONFIG_FILE"
  echo "CONFIG_MQ_IOSCHED_DEFAULT_ADIOS=y" >> "$DEFCONFIG_FILE"
fi

# ===== 启用Re-Kernel =====
if [[ "$APPLY_REKERNEL" == "y" || "$APPLY_REKERNEL" == "Y" ]]; then
  echo ">>> 正在启用Re-Kernel..."
  echo "CONFIG_REKERNEL=y" >> "$DEFCONFIG_FILE"
fi

# ===== 启用内核级基带保护 =====
if [[ "$APPLY_BBG" == "y" || "$APPLY_BBG" == "Y" ]]; then
  echo ">>> 正在启用内核级基带保护..."
  echo "CONFIG_BBG=y" >> "$DEFCONFIG_FILE"
  cd ./common
  curl -fsSL --retry 3 --retry-delay 2 https://github.com/cctv18/Baseband-guard/raw/master/setup.sh | bash || true
  sed -i '/^config LSM$/,/^help$/{ /^[[:space:]]*default/ { /baseband_guard/! s/selinux/selinux,baseband_guard/ } }' security/Kconfig
  if [[ ! -f security/baseband-guard/baseband_guard.c ]] ||
     ! grep -q 'baseband_guard' security/Kconfig ||
     ! grep -q 'baseband-guard' security/Makefile; then
    echo ">>> 错误：Baseband-guard 未完整写入内核树，构建中止" >&2
    exit 1
  fi
  cd ..
fi

# ===== 禁用 defconfig 检查 =====
echo ">>> 禁用 defconfig 检查..."
if [[ -f ./common/build.config.gki ]]; then
  sed -i 's/check_defconfig//' ./common/build.config.gki
fi

# ===== 一键伪装 /proc/version =====
if [[ -n "$SPOOF_VERSION" ]]; then
  echo ">>> 一键伪装 /proc/version..."
  SPOOF="$SPOOF_VERSION"
  # Linux version <release> (<USER>@<HOST>) (<COMPILER>) #<VER> SMP PREEMPT <TIMESTAMP>
  RELEASE=$(echo "$SPOOF" | sed -nE 's/^Linux version ([^ ]+) .*/\1/p')
  BUILD_USER=$(echo "$SPOOF" | sed -nE 's/.*\(([^ @]+)@([^ )]+)\).*/\1/p')
  BUILD_HOST=$(echo "$SPOOF" | sed -nE 's/.*\(([^ @]+)@([^ )]+)\).*/\2/p')
  COMPILER=$(echo "$SPOOF" | sed -nE 's/.*\) \((.*)\) #.*/\1/p')
  BUILD_VERSION=$(echo "$SPOOF" | sed -nE 's/.*\) #([0-9]+).*/\1/p')
  BUILD_TIMESTAMP=$(echo "$SPOOF" | sed -nE 's/.*\) #[0-9]+ SMP PREEMPT (.*)$/\1/p')

  if [[ -z "$RELEASE" || -z "$BUILD_USER" || -z "$BUILD_HOST" || -z "$COMPILER" || -z "$BUILD_VERSION" || -z "$BUILD_TIMESTAMP" ]]; then
    echo ">>> 错误：无法完整解析伪装字符串，请确认是原厂 cat /proc/version 的完整输出" >&2
    exit 1
  fi
  if [[ ! "$RELEASE" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][A-Za-z0-9._+-]+)?$ ]]; then
    echo ">>> 错误：release 含非法字符: $RELEASE" >&2
    exit 1
  fi
  if [[ ${#RELEASE} -gt 64 ]]; then
    echo ">>> 错误：release 过长（${#RELEASE}），UTS_RELEASE 最大 64 字符" >&2
    exit 1
  fi
  if [[ ! "$BUILD_VERSION" =~ ^[0-9]+$ ]]; then
    echo ">>> 错误：build version 非数字: $BUILD_VERSION" >&2
    exit 1
  fi
  if [[ "$COMPILER" == *'"'* ]]; then
    echo ">>> 错误：compiler 字符串含双引号，无法安全写入 mkcompile_h" >&2
    exit 1
  fi

  V=$(sed -n 's/^VERSION = //p' ./common/Makefile | head -n1)
  P=$(sed -n 's/^PATCHLEVEL = //p' ./common/Makefile | head -n1)
  S=$(sed -n 's/^SUBLEVEL = //p' ./common/Makefile | head -n1)
  SOURCE_VERSION="$V.$P.$S"
  if [[ -z "$V" || -z "$P" || -z "$S" ]]; then
    echo ">>> 错误：无法读取内核源码版本" >&2
    exit 1
  fi
  if [[ "$RELEASE" != "$SOURCE_VERSION" && "$RELEASE" != "$SOURCE_VERSION"-* ]]; then
    echo ">>> 错误：伪装 release ($RELEASE) 与源码版本 ($SOURCE_VERSION) 不一致" >&2
    echo ">>>       CONFIG_LOCALVERSION 只能伪装同版本内核的后缀" >&2
    exit 1
  fi

  RELEASE_SUFFIX="${RELEASE#"$SOURCE_VERSION"}"
  RELEASE_SUFFIX="${RELEASE_SUFFIX#-}"
  echo "    release=$RELEASE user=$BUILD_USER@$BUILD_HOST"
  echo "    version=$BUILD_VERSION timestamp=$BUILD_TIMESTAMP"
  echo "    localversion=$RELEASE_SUFFIX"

  if [[ -n "$RELEASE_SUFFIX" ]]; then
    SU sed -i "s|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=\"-${RELEASE_SUFFIX}\"|" ./common/arch/arm64/configs/gki_defconfig
  else
    SU sed -i 's|^CONFIG_LOCALVERSION=.*|CONFIG_LOCALVERSION=""|' ./common/arch/arm64/configs/gki_defconfig
  fi
  echo "CONFIG_LOCALVERSION_AUTO=n" >> ./common/arch/arm64/configs/gki_defconfig
  sed -i 's/${scm_version}//' ./common/scripts/setlocalversion

  # USER/HOST/VERSION/TIMESTAMP
  export KBUILD_BUILD_USER="$BUILD_USER"
  export KBUILD_BUILD_HOST="$BUILD_HOST"
  export KBUILD_BUILD_VERSION="$BUILD_VERSION"
  export KBUILD_BUILD_TIMESTAMP="$BUILD_TIMESTAMP"

  # COMPILER (mkcompile_h 无 env 入口)
  COMPILER_ESC=${COMPILER//\\/\\\\}
  COMPILER_ESC=${COMPILER_ESC//&/\\&}
  COMPILER_ESC=${COMPILER_ESC//|/\\|}
  sed -i "s|.*#define LINUX_COMPILER.*|#define LINUX_COMPILER \"${COMPILER_ESC}\"|" ./common/scripts/mkcompile_h
  SPOOF_RELEASE="$RELEASE"
  export SPOOF_RELEASE
  echo ">>> 伪装完成"
fi



# ===== 编译内核 =====
echo ">>> 开始编译内核..."
cd common
BUILD_ARGS="LLVM=-18 ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- CROSS_COMPILE_ARM32=arm-linux-gnuabeihf- CC=clang LD=ld.lld HOSTCC=clang HOSTLD=ld.lld O=out KCFLAGS+=-O2 KCFLAGS+=-Wno-error"
make -j$(nproc --all) $BUILD_ARGS gki_defconfig
make -j$(nproc --all) $BUILD_ARGS olddefconfig
make -j$(nproc --all) $BUILD_ARGS syncconfig

# ===== 校验关键配置是否真的落进最终 .config =====
# defconfig 里追加的行可能被依赖关系丢弃，必须以最终 .config 为准
"$SCRIPT_DIR/scripts/verify-config.sh" out/.config

if [[ -n "${SPOOF_RELEASE:-}" ]]; then
  ACTUAL_RELEASE=$(make -s $BUILD_ARGS kernelrelease)
  if [[ "$ACTUAL_RELEASE" != "$SPOOF_RELEASE" ]]; then
    echo ">>> 错误：kernelrelease=$ACTUAL_RELEASE，期望 $SPOOF_RELEASE" >&2
    exit 1
  fi
  echo ">>> 版本校验通过: $ACTUAL_RELEASE"
fi

make -j$(nproc --all) $BUILD_ARGS all
echo ">>> 内核编译成功！"

# ===== 校验 KMI 冻结结构体大小 =====
"$SCRIPT_DIR/scripts/verify-config.sh" out/.config out/vmlinux

# ===== 选择使用 patch_linux (KPM补丁)=====
# KPN 与 BakaSU/SukiSU/ksunext 内置 kpm 互斥，仅 k(原版KSU) 或 l(lkm/none) 时允许
OUT_DIR="$WORKDIR/kernel_workspace/common/out/arch/arm64/boot"
if [[ "$USE_PATCH_LINUX" == [yY] && ( "$KSU_BRANCH" == [kK] || "$KSU_BRANCH" == [lL] ) ]]; then
  echo ">>> 使用 kptools-linux 工具处理输出..."
  cd "$OUT_DIR"
  wget --timeout=60 --tries=3 https://github.com/KernelSU-Next/KPatch-Next/releases/latest/download/kptools-linux
  wget --timeout=60 --tries=3 https://github.com/KernelSU-Next/KPatch-Next/releases/latest/download/kpimg-linux
  chmod +x ./kptools-linux
  ./kptools-linux -p -i ./Image -k ./kpimg-linux -o ./oImage
  rm -f Image
  mv oImage Image
  echo ">>> 已成功打上KP-N补丁!"
fi

# ===== 克隆并打包 AnyKernel3 =====
cd "$WORKDIR/kernel_workspace"
echo ">>> 克隆 AnyKernel3 项目..."
git clone https://github.com/Alhkxsj/AnyKernel3 --depth=1

echo ">>> 清理 AnyKernel3 Git 信息..."
rm -rf ./AnyKernel3/.git

echo ">>> 拷贝内核镜像到 AnyKernel3 目录..."
cp "$OUT_DIR/Image" ./AnyKernel3/

echo ">>> 进入 AnyKernel3 目录并打包 zip..."
cd "$WORKDIR/kernel_workspace/AnyKernel3"

# ===== 如果启用 lz4kd，则复制 zram.zip 并放入当前目录 =====
if [[ "$APPLY_LZ4KD" == "y" || "$APPLY_LZ4KD" == "Y" ]]; then
  cp "$SCRIPT_DIR/zram.zip" .
fi

if [[ "$USE_PATCH_LINUX" == [yY] && ( "$KSU_BRANCH" == [kK] || "$KSU_BRANCH" == [lL] ) ]]; then
  wget --timeout=60 --tries=3 https://github.com/cctv18/KPatch-Next/releases/latest/download/kpn.zip
fi

# ===== 生成 ZIP 文件名 =====
ZIP_NAME="Anykernel3-${MANIFEST}"

if [[ "$APPLY_SUSFS" == "y" || "$APPLY_SUSFS" == "Y" ]] && [[ "$FEATURE_KSU" == "1" ]]; then
  ZIP_NAME="${ZIP_NAME}-susfs"
fi
if [[ "$APPLY_LZ4KD" == "y" || "$APPLY_LZ4KD" == "Y" ]]; then
  ZIP_NAME="${ZIP_NAME}-lz4kd"
fi
if [[ "$APPLY_LZ4" == "y" || "$APPLY_LZ4" == "Y" ]]; then
  ZIP_NAME="${ZIP_NAME}-lz4-zstd"
fi
if [[ "$USE_PATCH_LINUX" == [yY] && ( "$KSU_BRANCH" == [kK] || "$KSU_BRANCH" == [lL] ) ]]; then
  ZIP_NAME="${ZIP_NAME}-kpm"
fi
if [[ "$APPLY_BBR" == "y" || "$APPLY_BBR" == "Y" || "$APPLY_BBR" == "d" || "$APPLY_BBR" == "D" ]]; then
  ZIP_NAME="${ZIP_NAME}-bbr"
fi
if [[ "$APPLY_DROIDSPACES" == [sSeE] ]]; then
  ZIP_NAME="${ZIP_NAME}-dss"
fi
if [[ "$APPLY_ADIOS" == "y" || "$APPLY_ADIOS" == "Y" ]]; then
  ZIP_NAME="${ZIP_NAME}-adios"
fi
if [[ "$APPLY_REKERNEL" == "y" || "$APPLY_REKERNEL" == "Y" ]]; then
  ZIP_NAME="${ZIP_NAME}-rek"
fi
if [[ "$APPLY_BBG" == "y" || "$APPLY_BBG" == "Y" ]]; then
  ZIP_NAME="${ZIP_NAME}-bbg"
fi

ZIP_NAME="${ZIP_NAME}-v$(date +%Y%m%d).zip"

# ===== 打包 ZIP 文件，包括 zram.zip（如果存在） =====
echo ">>> 打包文件: $ZIP_NAME"
rm -f "../$ZIP_NAME"
zip -r "../$ZIP_NAME" ./*

# AK3 zip 注释
FULL_VERSION="${MANIFEST}-$(date +%Y%m%d)"
cat > ./ak3.log <<LOGEOF
Author: Axi
Kernel: $FULL_VERSION
Build: $(TZ='Asia/Shanghai' date +'%Y-%m-%d %H:%M:%S')
LOGEOF
zip -z "../$ZIP_NAME" < ./ak3.log

ZIP_PATH="$(realpath "../$ZIP_NAME")"
echo ">>> 打包完成 文件所在目录: $ZIP_PATH"

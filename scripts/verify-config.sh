#!/bin/bash
# Verify that requested features really landed in the final kernel config,
# and optionally verify the KMI-frozen struct sizes in vmlinux.
#
# Usage:
#   scripts/verify-config.sh <out/.config> [out/vmlinux]
#
# Feature switches (export before calling):
#   FEATURE_KSU=0|1
#   FEATURE_SUSFS=0|1
#   FEATURE_LZ4KD=0|1
#   FEATURE_BETTERNET=0|1
#   FEATURE_BBR=0|1|default
#   FEATURE_DROIDSPACES=0|standard|extend
#   FEATURE_ADIOS=0|1
#   FEATURE_REKERNEL=0|1
#   FEATURE_BBG=0|1
#   VERIFY_SOURCE_DEFAULTS=0|1   (default: 1, checks NTFS3/ZRAM)
set -euo pipefail

CONFIG_FILE=${1:-out/.config}
VMLINUX=${2:-}

if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "verify-config: config file not found: $CONFIG_FILE" >&2
  exit 1
fi

checks=0
failed=0

enabled() {
  [[ "${!1:-0}" == "1" ]]
}

require() {
  local name=$1
  checks=$((checks + 1))
  if ! grep -qx "CONFIG_${name}=y" "$CONFIG_FILE"; then
    echo "verify-config: missing CONFIG_${name}=y" >&2
    failed=1
  fi
}

require_value() {
  local name=$1 value=$2
  checks=$((checks + 1))
  if ! grep -qx "CONFIG_${name}=${value}" "$CONFIG_FILE"; then
    echo "verify-config: missing CONFIG_${name}=${value}" >&2
    failed=1
  fi
}

# Some tristate options are legitimately built as modules (for example
# BT_HCIVHCI follows CONFIG_BT=m). Accept either built-in or module.
require_tristate() {
  local name=$1
  checks=$((checks + 1))
  if ! grep -qE "^CONFIG_${name}=(y|m)$" "$CONFIG_FILE"; then
    echo "verify-config: missing CONFIG_${name}=y|m" >&2
    failed=1
  fi
}

# README promises these two are built in.
if [[ "${VERIFY_SOURCE_DEFAULTS:-1}" == "1" ]]; then
  require NTFS3_FS
  require ZRAM
fi

# Verify persistent crash logging (ramoops / pstore).
for opt in PRINTK PSTORE PSTORE_RAM PSTORE_CONSOLE PSTORE_PMSG; do
  require "$opt"
done

if enabled FEATURE_KSU; then
  require KSU
fi

if enabled FEATURE_SUSFS; then
  require KSU_SUSFS
  require KSU_SUSFS_SUS_MOUNT
  require KSU_SUSFS_SUS_MAP
fi

if enabled FEATURE_LZ4KD; then
  for opt in ZSMALLOC CRYPTO_LZ4HC CRYPTO_LZ4K CRYPTO_LZ4KD CRYPTO_842; do
    require "$opt"
  done
fi

if enabled FEATURE_BETTERNET; then
  for opt in NETFILTER_XT_MATCH_ADDRTYPE NETFILTER_XT_SET IP_SET IP6_NF_NAT; do
    require "$opt"
  done
  require_value IP_SET_MAX 65534
fi

case "${FEATURE_BBR:-0}" in
  0|"")
    # The source defconfig enables BBR; a disabled request must actually turn it off.
    checks=$((checks + 1))
    if grep -qx "CONFIG_TCP_CONG_BBR=y" "$CONFIG_FILE"; then
      echo "verify-config: BBR requested disabled but CONFIG_TCP_CONG_BBR=y" >&2
      failed=1
    fi
    ;;
  1)
    require TCP_CONG_BBR
    ;;
  default)
    require TCP_CONG_BBR
    require_value DEFAULT_TCP_CONG '"bbr"'
    ;;
  *)
    echo "verify-config: invalid FEATURE_BBR=${FEATURE_BBR}" >&2
    failed=1
    ;;
esac

case "${FEATURE_DROIDSPACES:-0}" in
  0|"") ;;
  standard|extend)
    for opt in \
      PID_NS IPC_NS USER_NS SYSVIPC DEVTMPFS NAMESPACES POSIX_MQUEUE \
      UTS_NS NET_NS CPUSETS CGROUP_FREEZER CGROUP_CPUACCT BLK_CGROUP BPF_SYSCALL \
      SECCOMP SECCOMP_FILTER KEYS INOTIFY_USER UNIX98_PTYS OVERLAY_FS VETH \
      NF_CONNTRACK NF_NAT IP_NF_IPTABLES IP_NF_FILTER IP_NF_NAT IP_NF_TARGET_MASQUERADE \
      NETFILTER_XT_MATCH_ADDRTYPE NETFILTER_XT_MATCH_CONNTRACK NETFILTER_XT_TARGET_MASQUERADE \
      NTSYNC MACVLAN UNIX_DIAG PROC_CHILDREN \
      FAIR_GROUP_SCHED CFS_BANDWIDTH CGROUP_PIDS CGROUP_DEVICE CGROUP_BPF MEMCG \
      ANDROID_KABI_RESERVE MODVERSIONS XFRM SKB_EXTENSIONS NETFILTER_XT_TARGET_TRACE; do
      require "$opt"
    done
    for opt in \
      NETFILTER_XT_TARGET_LOG NETFILTER_XT_MATCH_RECENT \
      BRIDGE BRIDGE_VLAN_FILTERING BRIDGE_NETFILTER NETFILTER_FAMILY_BRIDGE \
      NETFILTER_XT_MATCH_PHYSDEV VXLAN IPVLAN IPVLAN_L3S NET_L3_MASTER_DEV \
      NF_TABLES NF_TABLES_INET NF_TABLES_IPV4 NF_TABLES_IPV6 NF_TABLES_ARP NF_TABLES_NETDEV \
      NFT_CT NFT_MASQ NFT_NAT NFT_REDIR NFT_REJECT NFT_NUMGEN NFT_FWD_NETDEV \
      NFT_FIB_IPV4 NFT_FIB_IPV6 \
      IP_VS IP_VS_RR NETFILTER_XT_MATCH_IPVS IP_SCTP \
      IP_VS_WRR IP_VS_LC IP_VS_PROTO_TCP IP_VS_PROTO_UDP IP_VS_NFCT IP_VS_IPV6 \
      NETFILTER_XT_SET IP_SET IP_SET_HASH_IP IP_SET_HASH_NET \
      FW_LOADER_COMPRESS FW_LOADER_COMPRESS_XZ \
      TMPFS_POSIX_ACL TMPFS_XATTR XFS_FS BTRFS_FS DM_THIN_PROVISIONING; do
      require "$opt"
    done
    require_value IP_SET_MAX 65534
    if [[ "$FEATURE_DROIDSPACES" == "extend" ]]; then
      require_tristate BT_HCIVHCI
      require DRM_LINDROID_EVDI
    fi
    ;;
  *)
    echo "verify-config: invalid FEATURE_DROIDSPACES=${FEATURE_DROIDSPACES}" >&2
    failed=1
    ;;
esac

if enabled FEATURE_ADIOS; then
  require MQ_IOSCHED_ADIOS
  require MQ_IOSCHED_DEFAULT_ADIOS
fi

if enabled FEATURE_REKERNEL; then
  require REKERNEL
fi

if enabled FEATURE_BBG; then
  require BBG
fi

if [[ "${FEATURE_HMBIRD:-1}" == "1" ]]; then
  require HMBIRD_SCHED
else
  checks=$((checks + 1))
  if grep -qE "^CONFIG_HMBIRD_SCHED=(y|m)" "$CONFIG_FILE"; then
    echo "verify-config: hmbird requested disabled but CONFIG_HMBIRD_SCHED is set" >&2
    failed=1
  fi
fi

if [[ -n "$VMLINUX" ]]; then
  case "${FEATURE_DROIDSPACES:-0}" in
    standard|extend)
      if [[ ! -f "$VMLINUX" ]]; then
        echo "verify-config: vmlinux not found: $VMLINUX" >&2
        exit 1
      fi
      if ! command -v pahole >/dev/null 2>&1; then
        echo "verify-config: pahole not found, cannot check KMI struct sizes" >&2
        exit 1
      fi

      check_size() {
        local name=$1 expected=$2 actual
        checks=$((checks + 1))
        actual=$(pahole -C "$name" "$VMLINUX" 2>/dev/null |
          awk '/size:/ { for (i = 1; i <= NF; i++) if ($i == "size:") { gsub(/,/, "", $(i + 1)); size = $(i + 1) } } END { if (size != "") print size }' || true)
        if [[ -z "$actual" ]]; then
          echo "verify-config: pahole could not read struct $name" >&2
          failed=1
          return
        fi
        if [[ "$actual" != "$expected" ]]; then
          echo "verify-config: KMI struct $name changed: expected $expected, got $actual" >&2
          failed=1
        else
          echo "verify-config: $name = $actual bytes"
        fi
      }

      check_size task_struct 4800
      check_size rq 3840
      check_size task_group 512
      check_size css_set 424
      check_size cfs_rq 384
      check_size cgroup 1920
      check_size cgroup_root 6272
      check_size blkcg_gq 368
      check_size net 4160
      check_size netns_nf 224
      check_size netns_ipv4 768
      check_size net_device 2688
      check_size sk_buff 240
      check_size skb_ext 8
      check_size nf_queue_entry 88
      check_size net_bridge 1720
      check_size net_bridge_port 776

      # 大小相同也可能发生字段移动。核对 PLC110 原厂冻结的导出符号版本。
      symvers="$(dirname "$VMLINUX")/vmlinux.symvers"
      [[ -s "$symvers" ]] || symvers="$(dirname "$VMLINUX")/Module.symvers"
      if [[ ! -s "$symvers" ]]; then
        echo "verify-config: missing symbol versions next to $VMLINUX" >&2
        exit 1
      fi
      check_crc() {
        local name=$1 expected=$2 actual
        checks=$((checks + 1))
        actual=$(awk -v sym="$name" '$2 == sym && $3 == "vmlinux" { print tolower($1); exit }' "$symvers")
        if [[ "$actual" != "$expected" ]]; then
          echo "verify-config: $name expected $expected, got ${actual:-missing}" >&2
          failed=1
        fi
      }
      check_crc bio_alloc_bioset 0xcfecab4e
      check_crc submit_bio 0xce83ed34
      check_crc zstd_init_cctx 0x0a84b15d
      check_crc zstd_compress_cctx 0xf2628676
      check_crc init_net 0xc9119916
      check_crc nf_register_net_hook 0xe8867d7c
      check_crc nf_unregister_net_hook 0xa04b99c5
      check_crc nf_register_net_hooks 0xea5ec93a
      check_crc nf_unregister_net_hooks 0x8ebb9546
      check_crc nf_ct_attach 0x49279bb7
      check_crc register_netdevice 0x63dc944b
      check_crc skb_clone 0x2d1eb091
      check_crc __skb_ext_put 0x42e61877
      check_crc cgroup_taskset_first 0x3eac0313
      check_crc devcgroup_check_permission 0x9e9eab95

      # Run from the kernel root, as both builders do. Compare every shared
      # vmlinux symbol to the frozen GKI, including MTK symbols.
      checks=$((checks + 1))
      python3 "$(dirname "$0")/verify-gki-crcs.py" "$symvers" || failed=1
      ;;
  esac
fi

if [[ "$failed" -ne 0 ]]; then
  echo "verify-config: FAILED ($checks checks)" >&2
  exit 1
fi

echo "verify-config: OK ($checks checks)"

# 内核维护路线

基于 `oneplus/mt6991_v_15.0.2_ace5_ultra_6.6.89` 分支，6.6.89。

## 约束

- **所有调试/安全相关 CONFIG 一律不改，不关、不调。** 包括但不限于：KASAN / KASAN_HW_TAGS / PAGE_OWNER / PAGE_PINNER / KFENCE / UBSAN / DEBUG_MEMORY_INIT。
- 实测结论：这些项即便上游/社区文档说"可关"，在本设备上关掉会无法开机。不逐条赌，全部保留现状。
- **已知例外**：Droidspaces `extend` 模式为支持 systemd-coredump 会设 `CONFIG_STATIC_USERMODEHELPER=n`。这是安全加固项的例外，只在 `extend` 下启用；不要把它扩展到普通构建。
- SUSFS / KSU / HMBIRD 均为构建时外部 patch 注入，不在内核源码仓库内，源码层不动。

## 已完成

### 安全 backport（22 项）

CVE 修复（commit `f5d6ab3fb`）：
- CVE-2026-43499 rtmutex（含后续 40a25d59e85b 空指针守卫）
- CVE-2026-46242 epoll ep_remove UAF + ep_free kfree_rcu
- CVE-2026-53266 ebt_snat ARP 写越界
- CVE-2026-23111 nftables catchall genmask 反转
- hmbird.h 序列点 UB 修复

stable 8 项（commit `fd8d7cb3a`）：
- af_unix UAF tail->len（be309f8eae8b）
- fs/buffer bh_read UAF（7375f22495e7）
- ext4 hole length 溢出（02c7f7219ac0）
- ebtables compat_mtw OOB（f438d1786d65）
- ipv6 mcast MLD UAF（791c91dc7a9d）
- ctnetlink refcount 泄漏（de788b2e6227）
- blk-cgroup rstat flush UAF（0ab5ee5a1bad）
- xfrm policy inexact bin UAF（7f2d76c9c032）

f2fs 7 项（commit `619b50381`）：
- f2fs write_end_io UAF node_inode（2d9c4a4ed4ee）
- f2fs get_dnode_of_data OOB（77de19b6867f）
- f2fs corrupted nid 检测（8fc6056dcf7）
- f2fs __destroy_extent_node bug_on 删除（1f70ddb2）
- f2fs fiemap 边界处理（95e159ad3e52）
- f2fs discard_cmd_cnt 竞态（6af249c996f）
- f2fs multidev trace 修复（eb2ca3ca9835）
- f2fs pin file offset rounddown（4275b59673e）

hmbird 6 项：
- set_audio_thread_sched_prop RCU UAF
- MT6991 集群拓扑 cpu6 partial→big
- hmbird_ops_disabling stub 补全
- cgroup_put(NULL) 防护
- heartbeat 超时 2.5s→10s
- see=NULL 死代码清理

### stable 6.6.90-6.6.163 CVE 回移（commit `32c20a87`）

- af_packet: prb_calc_retire_blk_tmo 整数溢出（56d82862a0a2）
- net: packet_release fanout UAF（fb9e0c1eeb39）
- Bluetooth: l2cap_sock_cleanup_listen UAF（b5c2c3d0e9c4）
- io_uring/poll: multishot recv 缺失 EOF（e6f2c5a7d1b8）
- f2fs: f2fs_compress_write_end_io sbi UAF（39d4ee19c1e7）
- usb: storage: USB bulk transport 内存泄漏（41e99fe20051）
- arm64: erratum 4118414（CVE-2025-10263），仅启用本树已有 MIDR 的核心（A710/X2/X3/X4/X925/N1/N2/V2/V3）

未回移：erofs lcn u64（仅 32-bit 平台）、Xen/VFIO/iommu-amd/gpio-rockchip/isofs/smb/mac80211 等本树未启用的子系统。

### 调度器调研结论（2026-12）

- 6.6 默认调度器即 EEVDF（`sysctl_sched_base_slice`）。
- scx_lavd 不可用：sched_ext 6.6 官方回移分支停在 v6.6.4（2023-12），且会给 `task_struct` 增加字段破坏 KMI。
- BORE 不可用：只有 6.12+ 补丁，且同样会修改 `task_struct`/`sched_entity`。
- 可行路径：关闭 `CONFIG_HMBIRD_SCHED` 回纯 EEVDF，或调 `sched_base_slice`/uclamp，不引入新结构。

### EEVDF 回移与 hmbird 开关（2026-12）

- `sched/fair: Forfeit vruntime on yield`（`b0515a899ad1`）：修复 yield 后 vruntime 领先导致的调度循环。
- `sched/fair: optimize the PLACE_LAG when se->vlag is zero`（`4423af84b297`）：少一次无意义的 PLACE_LAG 计算。
- 默认 base slice 750us → 700us（`e9bed533ec80` 的常量部分）。
- **未回移** `6d71a9c61604` / `c70fc32f4443`（EEVDF entity placement 修复）：它们依赖 6.12+ 的 `se->rel_deadline` 字段，而本树 `struct sched_entity` 没有该字段；该结构在 `android/abi_gki_aarch64.stg` 中冻结，加字段会破坏 KMI。
- 构建流新增 hmbird 开关：
  - builder：交互项 `是否启用 hmbird 调度类`
  - workflow：`hmbird_enable` 输入（默认 true）
  - 关闭时追加 `CONFIG_HMBIRD_SCHED=n`，`verify-config.sh` 按 `FEATURE_HMBIRD` 断言最终 `.config`
- 云端 CI `47466910800` / `47472915915` 验证 `hmbird=false` 路径通过（verify-config 74 / 79 checks，KMI 不变）。

### 功能增强

- ZRAM =m → =y（内置进 vmlinux）
- NTFS3_FS

### 构建流

- AK3 fork + rebrand（Alhkxsj/AnyKernel3）
- release_enable 选项
- spoof_version 一键伪装 /proc/version
- SUSFS try_umount 关闭（droidspaces 兼容）
- kpm 互斥检查
- USER_NS + fix_oplus_bsp_midas ghost-task guard
- SYSVIPC kABI 已在内核源码 `task_struct` 的 KABI reserve 3/4/5 中实现，构建流不再打 `fix_sysvipc_kabi_6_7_8.patch`（旧 patch 已删除）
- CVE-2026-43499 patch 已合入源码，构建流步骤已移除
- 内核源码集成了 cgroup CPU、PID、devices 和桥接过滤的 KABI 适配
- 构建后由 `scripts/verify-config.sh` 校验功能配置和 Droidspaces KMI 结构体大小，不再只检查 5 个 cgroup 配置

## 构建校验

`scripts/verify-config.sh <out/.config> [out/vmlinux]` 被 workflow 和 local builder 共用：

- 按 `FEATURE_*` 开关检查最终 `.config`：KSU、SUSFS、LZ4KD、BBR、better-net、Droidspaces、ADIOS、Re-Kernel、BBG 等；
- 固定检查 `CONFIG_NTFS3_FS=y`、`CONFIG_ZRAM=y`；
- BBR 默认项必须通过 `CONFIG_DEFAULT_BBR=y` 选择（`DEFAULT_TCP_CONG` 是 choice 派生字符串，直接赋值无效）；
- 源码 `gki_defconfig` 默认 `CONFIG_TCP_CONG_BBR=y`，因此 BBR 关闭分支必须显式写 `CONFIG_TCP_CONG_BBR=n`，校验脚本也会反向断言；
- Droidspaces `extend` 的 `BT_HCIVHCI` 在 `CONFIG_BT=m` 下会解析为 `m`，校验按 `y|m` 接受；
- Droidspaces 构建额外用 `pahole` 校验 17 个结构体的大小，并用 `vmlinux.symvers` 或 `Module.symvers` 校验 15 个关键符号版本及所有可比的 GKI 和 MTK 符号版本。
- 任何被请求但没真正落进 `.config` 的功能都会中止构建，避免产出名不副实的刷机包。
- `kernel_suffix` / `CONFIG_LOCALVERSION` 只接受半角 `[A-Za-z0-9._+-]`；全角字符（例如 `～`）会被拒绝，并在日志中指出具体非法字符。
- 2026-12-05 CI `47514476093`（`hmbird_enable=true`、Droidspaces `extend`）成功：配置阶段 77 项、KMI 阶段 82 项校验通过，产物 `AnyKernel3_BakaSU_35304_6.6_Alhkxsj_Ciallo.zip`。

## 容器 CPU / 内存限制（CGROUP_PIDS + CFS_BANDWIDTH）

### 背景

Droidspaces 的「CPU 限制」和「内存限制」需要 cgroup v2 的 `cpu` / `memory` / `pids` 控制器：

- CPU 限制（`cpu.max` / `cpu.weight`）→ `CONFIG_CFS_BANDWIDTH`
- 进程数限制（`pids.max`）→ `CONFIG_CGROUP_PIDS`
- 内存限制（`memory.max` / `memory.low`）→ `CONFIG_MEMCG`，defconfig 默认已开

早期直接在 defconfig 追加这两项会 bootloop（commit `19de85d` / `1a65f91` 记录）。

### 根因

不是这两项本身有问题，是它们会改 KMI 冻结结构体的字节大小：

| 结构体 | KMI 冻结 | 只加配置 | 原因 |
|---|---|---|---|
| `task_group` | 512 | **768** | `struct cfs_bandwidth` 从 0 字节变成 ~256 字节 |
| `css_set` | 424 | **448** | `SUBSYS(pids)` 让 `subsys[]` 从 7 项变 8 项 |

本机 `arch/arm64/configs/gki_defconfig` 带 `CONFIG_MODVERSIONS=y`，而 `/vendor/lib/modules` 下的模块是按冻结布局（`android/abi_gki_aarch64.stg`）编译的。结构体一变，模块加载时 CRC 校验失败，boot 早期关键 oplus 模块起不来 → bootloop。

### 解法

内核源码已集成并扩展原有的 `fix_cgroup_limits_kabi_6.6.89.patch`（源自 Goldzxcbug/sm8750_Droidspaces commit `a94c3d5`）。构建脚本不再重复应用旧补丁。

- pids、devices 共享分配在公开对象之后的私有存储，分别使用独立槽位。启动期静态对象使用独立静态存储。
- 把 CFS 带宽状态搬到 `task_group` 私有 slab 分配区（`cfs_bandwidth` 在结构体里退化成 0 字节占位），root 组和 rq 的 CSD 状态用独立静态存储
- 控制器遍历改走 `CGROUP_SUBSYS_COUNT_ACTIVE`，KMI 可见的数组边界一个不动
- cgroup 和调度器不复用 KABI 保留槽或 MTK `ANDROID_VENDOR_DATA_ARRAY`。网络部分只复用已核对的 Android KABI 槽。

### 早期 CPU 和 PID 补丁实测（本机 MTK 6.6.89 树）

`patch -p1 -F 3` 零 fuzz 应用（13 个文件，仅 `kernel/sched/core.c`、`kernel/sched/sched.h` 有 -1 行偏移），
`kernel/cgroup/` + `kernel/sched/` 全部编译通过。pahole 结果与 `android/abi_gki_aarch64.stg` 完全一致：

| 结构体 | KMI 冻结 | 打补丁 + 开配置后 |
|---|---|---|
| `task_group` | 512 | 512 |
| `css_set` | 424 | 424 |
| `cfs_rq` | 384 | 384 |
| `cgroup` | 1920 | 1920 |
| `cgroup_root` | 6272 | 6272 |

这些配置只在 Droidspaces 开启时追加，适用于原厂关闭 CFS_BANDWIDTH、CGROUP_PIDS、CGROUP_DEVICE 和 BRIDGE_NETFILTER 的 PLC110。

### 与 Goldzxcbug/sm8750_Droidspaces 的差异核对（2026-10）

对方仓库 = cctv18/oppo_oplus_realme_sm8750 的分支。逐项核对结果：

**已移植到本仓库**

- `fix_cgroup_limits_kabi_6.6.89.patch`（对方 commit `a94c3d5`）
- `MACVLAN` / `UNIX_DIAG` / `PROC_CHILDREN` 三个配置
- 编译后校验 `out/.config` 里关键项确实为 y
- `fix_oplus_bsp_midas.patch` 的 `CONFIG_REFCOUNT_FULL` 引用计数保护

**已在我方内核源码中，无需再移植**（`Alhkxsj/android_kernel_oneplus_mt6991` 与 `cctv18/android_kernel_oneplus_mt6991` 同分支，但是各自独立 import 的历史）

- CVE-2026-43499 rtmutex：源码已是新版 `scoped_guard(raw_spinlock, &waiter_task->pi_lock)` 写法（对方 patch 文件还是旧写法，**不要回退**）
- `sched_move_task` 去掉未初始化的 `struct task_group *group`（对方 commit `4bb9993a0`）
- binder `binder_add_freeze_work()` node UAF 修复（`prev` + `binder_put_node`）
- binder `delivered_freeze` / `BINDER_WORK_FROZEN_BINDER` 全套
- dma-buf CMA heap off-by-one（`vmf->pgoff >= buffer->pagecount`）
- memcontrol `mem_cgroup_replace_folio`（MTK_VM_DEBUG）
- ADIOS（`block/adios.c`）、TCP Brutal（`net/ipv4/tcp_brutal.c`）、Re-Kernel（`drivers/rekernel/`）驱动源码

**有意不移植**

- `other_patch/fengchi.patch`：风驰 scx 调度器，73 文件重写 hmbird。补丁要删 `tools/sched_ext/*`，而本树无这些文件，`patch` 会卡在交互式提问；且会覆盖本仓库已记录的 hmbird 修复。要移植须单独评估并补齐缺失文件。
- hmbird `init_isolate_cpus()` 拓扑：对方把 cpu6 设为 `partial`，本仓库已按 4×A520 + 3×A725 + 1×X925 改为 `big`（MT6991 cpu6 是 A725），保持现状。
- 对方 `fix_oplus_bsp_midas.patch` 里 `strscpy` → `strncpy` + `"ghost-task-sentinel"`：`TASK_COMM_LEN` 只有 16，该字符串 17 字符，`strncpy` 会导致 `comm` 没有结尾 NUL，属回退，不采纳。
- `other_patch/cve-2026-43499-rtmutex-6.6.patch`：已删除。修复早已合入源码（commit `f5d6ab3fb`），构建流步骤也已移除，留着的是比源码更旧的写法，容易误导。

## 容器网络 / 文件系统扩展（2026-12，QEMU 实测）

Droidspaces 构建在原有清单外追加以下配置（均为 y，QEMU `virt` 启动实测可用）：

- 网络：`BRIDGE_VLAN_FILTERING`、`VXLAN`、`IPVLAN`、`NF_TABLES` 全家（`NF_TABLES_INET/IPV4/IPV6/ARP/NETDEV`、`NFT_CT/MASQ/NAT/REDIR/REDIRECT/REJECT/NUMGEN/FWD_NETDEV/FIB_IPV4/FIB_IPV6`）、`IP_VS` + `IP_VS_RR` + `NETFILTER_XT_MATCH_IPVS`、`IP_SCTP`
- 文件系统/存储：`TMPFS_POSIX_ACL`、`TMPFS_XATTR`、`XFS_FS`、`BTRFS_FS`、`DM_THIN_PROVISIONING`

标准版和扩展版都启用 `CGROUP_DEVICE`、`BRIDGE_NETFILTER`、`NETFILTER_XT_MATCH_PHYSDEV`。cgroup v1 挂载 devices 控制器后使用 devices.allow 和 devices.deny。v2 使用 `CGROUP_BPF` 的设备程序，没有 devices.allow 接口。

`netns_nf` 的第一个保留槽保存每个网络命名空间的扩展指针，桥接钩子与 IPVS 共用这块存储。`skb_ext` 的私有区域保存桥接扩展偏移，原厂 XFRM 编号保持 0。`net_bridge`、`net_bridge_port` 和 `nf_queue_entry` 的可选数据随所属对象分配，原厂字段不移动。

桥接 IPv4、IPv6 和 ARP 的过滤开关沿用上游默认值 1。容器以外的桥接也会受防火墙规则影响，真机验证包括热点、VPN 和网络共享。构建结束时检查结构体大小以及网络、cgroup 关键符号的冻结 CRC。通过检查后仍需验证真机启动及厂商模块加载。

以下是启用上述选项之前的历史测试记录。

QEMU 验证（6.6.89 + cgroup KABI / midas / ntsync / lz4 / zstd 补丁，`gki_defconfig` 全量 + KASAN）：

- `unshare`（mnt/pid/ipc/uts/net）、cgroup v2 挂载、`/dev/ntsync` 均正常
- bridge / veth / macvlan / ipvlan / vxlan 创建成功，overlay 可挂载
- `/proc/filesystems` 含 xfs、btrfs；`/proc/cgroups` 含 pids（无 devices，符合预期）
- KMI：`task_group=512`、`css_set=424`、`cfs_rq=384`、`cgroup=1920`、`cgroup_root=6272`
- Image 体积增量约 3.6 MiB（含 XFS/BTRFS/DM_THIN 对比基线）

## 待办

### 1. 安全（最高优先级）

6.6.90–6.6.163 的 CVE 已完成回移（6 项 + arm64 erratum 4118414，commit `32c20a87`）。后续每月按 6.6.y changelog 继续筛选未合入的 CVE。

### 2. 性能调优（运行时，不改源码）

- hmbird rescue 阈值（parctrl_high_ratio 55→70-75，proc 可调）
- TCP buffer（tcp_rmem/tcp_wmem，sysctl 可调）
- hmbird ravg window（sched_ravg_window_frame_per_sec，proc 可调）

### 3. 上游同步

| 项目 | 频率 | 来源 |
|---|---|---|
| stable 6.6.y CVE | 每月 | kernel.org 6.6.y changelog；已回移到 6.6.163（2026-12） |
| BakaSU / SUSFS | 跟发布 | Baka-SU/BakaSU |
| lz4 / zstd | 半年 | 上游 release |
| HMBIRD | 不定期 | OPPO 提交 |

## backport 规范

1. 拿到上游 commit 全文（含 `Fixes:` 行），不只看 CVE 描述。
2. 检查是否有后续修复（`Fixes: <sha>` 指向刚合入的那条）。
3. 适配本树差异：
   - 缺失的宏（如 `__free(fput)` 是 6.18+）→ 手工等价改写
   - 缺失的函数拆分（如 `ep_remove_file/ep_remove_epi`）→ 内联到现有函数
   - 注释精简，不照搬上游长段
4. 编译验证：`make O=/tmp/kbuild ARCH=arm64 CC=aarch64-linux-gnu-gcc KCFLAGS+=-Wno-error <target>.o`
   - 必须带 `-Wno-error`，因 `include/linux/sched/hmbird.h` 有既有 sequence-point 警告。
   - 无 vendor defconfig 时用 `gki_defconfig` + `./scripts/config -m NF_TABLES` 补依赖。
5. 提交者只保留本人，不加 Co-Authored-By。

## 构建脚本协同

构建仓库的 builder / workflow 现在直接使用仓库内的 patch 文件，不再 `wget` 自己的 patch。内核源码仓库合入修复后，必须同步删除对应本地 patch 和 apply 步骤，否则 `set -e` 下 patch 失败会中断构建。已处理：CVE-2026-43499 的 patch 步骤已从 builder 和 workflow 中移除；旧 `fix_sysvipc_kabi_6_7_8.patch` 已删除（源码已有 reserve 3/4/5 实现）。

### PLC110 的块设备和压缩兼容性

Btrfs 会选择 BLK_CGROUP_PUNT_BIO。队列和锁必须跟随 blkcg_gq 私有分配，保持公开对象 368 字节。Zstd 1.5.7 中需要具体压缩上下文的两个辅助函数单独编译，避免向既有导出接口引入私有类型。构建脚本在压缩补丁冲突时终止。增强网络启用 IPv6 NAT 时，镜像配置保留真实值。部分固件可能出现 VINTF 提示，需在目标固件验证。

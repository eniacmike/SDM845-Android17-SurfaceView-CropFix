# SDM845 Android 17 SurfaceView 硬解 128×128 裁剪修复模块

> **Global SurfaceView Hardware Video Decode 128×128 Crop Fix for Snapdragon 845 (Android 16 QPR2 / Android 17 Custom ROMs)**

一个面向 **KernelSU / BakaSU (ReSukiSU) / APatch / Magisk** 的轻量级系统模块，彻底修复骁龙 845（小米 8 `dipper` 等旧款 32 位 Codec2 Vendor 机型）升级至 **Android 16 QPR2 / Android 17 (API 37)** 类原生 ROM 后，使用 `SurfaceView` 硬件解码视频时画面被锁死裁剪在左上角 **`128×128`** 的全局 Bug。

---

## 症状表现 (Symptoms)

在刷入 Android 17（如 Halcyon 等 AOSP 17 衍生 ROM）的骁龙 845 设备上：
- 使用 **Moonlight（原版 / V+ 基地版）**、**哔哩哔哩（SurfaceView 渲染）**、**MPV / MX Player** 等直接通过 `SurfaceView` 硬解输出的 App 时，视频画面仅显示左上角 `128×128` 像素区域（或比例异常）；
- 切换为软解（`c2.android.*.decoder`）或强制改用 `TextureView` 渲染载体时画面恢复正常；
- `adb logcat` 中可见硬件解码器底层实际已完成全分辨率解码（如 `1920x1088`），但 `CCodecConfig` 输出裁剪被重置为 `128×128`：
  ```text
  I Surface     : Creating surface for consumer SurfaceView[...](BLAST Consumer) with slotExpansion=1 for 64 slots
  E QC2Interface: Failed to query parameters
  D CCodecConfig:   c2::u32 raw.crop.width = 128
  D CCodecConfig:   c2::u32 raw.crop.height = 128
  I QC2Comp     : [hevcD] Stats: Stream: 60.00fps 15.0Mbps 1920x1088
  ```

---

## 根因剖析 (Root Cause)

1. **Android 17 `BLASTBufferQueue` 默认开启无限槽位扩展 (`slotExpansion=1`)**  
   在 Android 16 QPR2 / Android 17 的 `libgui.so` 中，`BLASTBufferQueue::createBufferQueue` 会无条件调用 `BufferQueueConsumer::allowUnlimitedSlots(true)`，将所有 `SurfaceView` 对应的 `BufferQueueCore::mAllowExtendedSlotCount` 置为 `1`（日志表现为 `slotExpansion=1 for 64 slots`）。而 `TextureView`（`SurfaceTexture`）未调用该接口，仍保持 `slotExpansion=0`。

2. **旧版 32 位高通 Codec2 HAL 兼容性断层**  
   骁龙 845 Vendor 分区运行的是旧版 32 位 `vendor.qti.media.c2@1.0-service`（`c2.qti.avc.decoder` / `c2.qti.hevc.decoder`）。当解码输出直接绑定至开启了 `slotExpansion=1` 的 `SurfaceView` 生产者接口时，旧版 VNDK `HGraphicBufferProducer` 与扩展槽位状态发生兼容异常，导致首帧输出端口重配置失败，`CCodecConfig` 回退使用默认 `raw.crop = 128×128`。

---

## 修复方案与特性 (How It Works)

本模块对 `/system/lib64/libgui.so` 与 `/system/lib/libgui.so` 中的导出符号 `_ZN7android19BufferQueueConsumer19allowUnlimitedSlotsEb`（`BufferQueueConsumer::allowUnlimitedSlots(bool)`）进行了最小字节级短路补丁：

- **ARM64 (`lib64/libgui.so`)**：`mov w0, wzr; ret`（8 Bytes，直接返回 `NO_ERROR = 0`）
- **ARM32 Thumb-2 (`lib/libgui.so`)**：`movs r0, #0; bx lr`（4 Bytes，直接返回 `NO_ERROR = 0`）

### 核心优势
- **全局生效、零性能损耗**：无需修改任何第三方 App，原版 Moonlight、播放器、浏览器等所有 `SurfaceView` 硬解应用全部恢复原生全屏分辨率，并完整保留高通 DPU 硬件叠加层（HWComposer Overlay）零拷贝直通、超低延迟与低功耗特性。
- **不依赖 Zygisk + 内置 SuSFS `sus_kstat` 自动隐身（v1.1 新增）**：
  - 模块采用标准文件挂载并保留原厂 `u:object_r:system_lib_file:s0` SELinux 上下文，零代码注入；
  - 针对 `libgui.so` 在 `zygote` 阶段即被预加载至所有应用内存（单纯 bind mount 会在 `/proc/self/maps` 暴露 `/data` 分区设备号并触发 Momo 提示「检测到被 Magisk 模块修改的文件」）的问题，内置 `post-fs-data.sh` + `post-mount.sh` 双阶段脚本，开机自动采集原厂 `libgui.so` 元数据并调用 `ksu_susfs` 完成 `sus_kstat` 伪装。
- **OTA 自适应与双重防变砖保护（v1.1 增强）**：
  - **刷入阶段**：`customize.sh` 严格校验系统 `libgui.so` 的 SHA-256（同时兼容全新刷入与已挂载状态下的在线覆盖升级），ROM 不匹配时自动安全中止；
  - **开机阶段**：若系统小版本 OTA 未改动 `libgui.so` 二进制（仅 `/system` 分区重打包导致 inode 变化），开机自动重新采集新元数据并同步 SuSFS 伪装；若跨版本 OTA 导致原厂 `libgui.so` 二进制发生变更，挂载前会自动禁用模块跳过替换，彻底杜绝 OTA 后卡开机风险。
- **管理器一键手动同步（v1.1 新增）**：内置 `action.sh`，可在 **KernelSU / BakaSU (ReSukiSU)** 管理器模块卡片上直接点击 **操作（Action）** 按钮手动同步 SuSFS 伪装并查看实时输出。

---

## 修复前后日志对比 (Verification)

刷入重启后，全系统 `SurfaceView` 自动回退至标准 64 槽位（`slotExpansion=0`），`c2.qti.avc/hevc.decoder` 原生输出完整分辨率：

```text
I Surface     : Creating surface for consumer SurfaceView[com.limelight.qiin/com.limelight.Game](BLAST Consumer) with slotExpansion=0 for 64 slots
D CCodecConfig:   c2::u32 raw.crop.width = 1920
D CCodecConfig:   c2::u32 raw.crop.height = 1080
I QC2Comp     : [hevcD] Stats: Works: Q: 854/Done 854 | Stream: 61.99fps 15.0Mbps 1920x1088 | Pending(0)
```

---

## 适用环境与安装方法 (Installation)

- **已验证机型 / 系统**：Xiaomi Mi 8 (`dipper`, Snapdragon 845) — Halcyon Android 17 (`SDK 37`)
  - `lib64/libgui.so` 原版 SHA-256：`109b18577c3e69e71f6cb158c9b54bfbae38622595751c48515332b9bd913dd9`
  - `lib/libgui.so` 原版 SHA-256：`ba8b7a5899942104b8e5f2a1ec889c362cd4d5cbfe0af55a2c348daff21a8177`
- **Root 管理器**：KernelSU / BakaSU (ReSukiSU) / APatch / Magisk
- **隐藏依赖（可选，强烈推荐）**：内核支持 `CONFIG_KSU_SUSFS_SUS_KSTAT=y` 并已安装 `susfs4ksu` 模块（未安装 SuSFS 时不影响硬解修复功能本身，脚本会自动跳过隐身步骤）

### 刷入步骤
1. 下载最新 Release 的 `sdm845_a17_c2_crop_fix-v1.1.zip`。
2. 在 **KernelSU / BakaSU (ReSukiSU) / APatch / Magisk** 管理器中刷入模块并**重启手机**。
3. 如需在运行中手动重新同步 SuSFS 伪装，打开管理器 → 模块 → 点击本模块的 **操作（Action）** 按钮即可。

---

## 模块目录结构 (Structure)

```text
sdm845_a17_c2_crop_fix/
├── META-INF/
├── customize.sh         # 安装时执行 SHA-256 兼容性校验、设置权限与 SELinux 上下文
├── module.prop          # 模块元信息
├── post-fs-data.sh      # 挂载前执行 OTA 防变砖校验并采集原厂 libgui.so 的 stat 元数据
├── post-mount.sh        # 挂载后自动调用 ksu_susfs 应用 sus_kstat 伪装
├── action.sh            # 管理器「手动更新 / 同步」按钮脚本
└── system/
    ├── lib/libgui.so
    └── lib64/libgui.so
```

---

## 注意事项 (Notes)

- 若此前在 `/data/adb/susfs4ksu/sus_kstat_statically.json` 中手动添加过 `libgui.so` 的静态伪装条目，升级到 `v1.1` 后请将其移除，避免静态旧值覆盖模块自动采集的最新元数据。
- 小版本 OTA（未改动 `libgui.so` 二进制）升级后可直接自动适配；若跨版本 OTA 修改了原厂 `libgui.so`，模块会在开机挂载前自动禁用以保护系统正常启动，届时需基于新版 `libgui.so` 重新打补丁后再启用。

---

## 更新日志 (Changelog)

### v1.1
- 新增 `post-fs-data.sh` + `post-mount.sh` 双阶段 SuSFS `sus_kstat` 动态采集与伪装，解决 Momo 报「检测到被 Magisk 模块修改的文件」。
- 新增开机阶段原厂 `libgui.so` SHA-256 校验，支持小版本 OTA 自动更新 inode 伪装、跨版本不兼容 OTA 自动禁用防卡开机。
- 新增 `action.sh`，支持在 KernelSU / BakaSU 管理器模块页一键手动同步 SuSFS 伪装。
- 优化 `customize.sh`，支持在 v1.0 已挂载生效状态下直接在线覆盖升级。

### v1.0
- 初始发布，修复骁龙 845 Android 17 `SurfaceView` 硬解 `128×128` 画面裁剪问题。

---

## 作者 (Authors)

- **Antigravity & eniacmike**

---

## 开源协议 (License)

- 本仓库的模块脚本与文档基于 **MIT License** 开源（详见 [LICENSE](LICENSE)）。
- Release 中附带的 `libgui.so` 补丁文件源自 AOSP / Halcyon（采用 **Apache License 2.0**）。

# SDM845 Android 17 SurfaceView 硬解 128×128 裁剪修复模块

> **Global SurfaceView Hardware Video Decode 128×128 Crop Fix for Snapdragon 845 (Android 16 QPR2 / Android 17 Custom ROMs)**

一个面向 **KernelSU / ReSukiSU / APatch / Magisk** 的轻量级系统模块，彻底修复骁龙 845（小米 8 `dipper` 等旧款 32 位 Codec2 Vendor 机型）升级至 **Android 16 QPR2 / Android 17 (API 37)** 类原生 ROM 后，使用 `SurfaceView` 硬件解码视频时画面被锁死裁剪在左上角 **`128×128`** 的全局 Bug。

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

- **ARM64 (`libgui64.so`)**：`mov w0, wzr; ret`（8 Bytes，直接返回 `NO_ERROR = 0`）
- **ARM32 Thumb-2 (`libgui.so`)**：`movs r0, #0; bx lr`（4 Bytes，直接返回 `NO_ERROR = 0`）

### 核心优势
- **全局生效**：无需修改任何第三方 App，原版 Moonlight、播放器、浏览器等所有 `SurfaceView` 硬解应用全部恢复原生全屏分辨率，并完整保留高通 DPU 硬件叠加层（HWComposer Overlay）零拷贝直通、超低延迟与低功耗特性。
- **不依赖 Zygisk、零进程注入**：采用标准 KernelSU / Magisk 文件挂载（OverlayFS / Magic Mount），保留原厂 `u:object_r:system_lib_file:s0` SELinux 上下文，不注入任何进程，不触发额外检测。
- **防刷错 / 防 OTA 变砖保护**：`customize.sh` 内置原版 `libgui.so` SHA-256 严格校验——若设备 ROM 版本不匹配或后续 OTA 更新导致系统 `libgui.so` 变动，模块在刷入阶段会自动安全中止，杜绝卡开机风险。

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
- **Root 管理器**：KernelSU / ReSukiSU / APatch / Magisk

### 刷入步骤
1. 在 Releases 页面下载 `SDM845-A17-SurfaceView-CropFix-v1.0-KSU.zip`；
2. 打开 **KernelSU / ReSukiSU / Magisk** → **模块** → **从本地安装**，选择下载的压缩包；
3. 确认校验通过并部署成功后，**重启手机**即可全局生效。

---

## 作者 (Authors)

- **Antigravity & eniacmike**

---

## 开源协议 (License)

- 本仓库的模块脚本与文档基于 **MIT License** 开源（详见 [LICENSE](LICENSE)）。
- Release 中附带的 `libgui.so` 补丁文件源自 AOSP / Halcyon（采用 **Apache License 2.0**）。

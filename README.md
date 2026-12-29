# Emulsion 1.0 RC · native iPad build 11

## Daily builds

Open Emulsion.xcodeproj in Xcode 27 or use GitHub Actions → Emulsion checks → Run workflow → iteration/emulsion-device-ci. The workflow on this branch also runs on push. No changes to main are needed to build this branch. Select the branch explicitly when dispatching.

- Device: bash device.sh builds Release for generic iOS with the iPhoneOS SDK, arm64 and iPad family 2. The runner checks the Xcode major version and records the toolchain, SDK and commit. The xcode-27 runner can receive patch updates.
- Download Emulsion-iPadOS-arm64-Release-UNSIGNED within 14 days. Unzip the Actions wrapper, then unpack the inner .xcarchive.zip on a Mac. verification.txt gives the SHA-256 of the inner ZIP. The workflow reopens that ZIP and checks the Mach-O platform, CPU, bundle metadata and absence of signing. This archive cannot be installed directly. Changing the extension to .ipa will not sign it.
- Windows: download the separate Emulsion-iPadOS-IPA-UNSIGNED artifact and extract the outer ZIP once. Run Get-FileHash .\Emulsion-iPadOS-arm64-Release-UNSIGNED.ipa -Algorithm SHA256 in PowerShell and compare with the .sha256 file before signing. The IPA wraps Payload/Emulsion.app from this same checked device archive. It still needs authorized signing and provisioning before installation. CI verifies the unpacked files against the archive, checks platform and permissions, and reports any bundled extensions. No signing accounts or profiles enter CI. Requested retention is 60 days, subject to repository limits.
- Regression: bash simulator.sh builds the shared native scheme in Debug and launches the sample on an iPad simulator. On local macOS set RUNNER_TEMP to a writable temporary directory. The ipad-preview artifact contains preview.png, landscape.png and finish.png. The separate Linux job runs the synthetic reference checks.
- Backup: Emulsion-playground contains the Swift Playground sources (manifest build 10). The native app uses the same App.swift, Studio.swift and PhotoIO.swift directly. Keep project target membership in sync when adding files. Package.swift stays outside the native target.

## Run on your iPad

For personal development on a trusted Mac, sign in to Xcode yourself, choose Emulsion → Signing & Capabilities, select your Personal Team, use an available unique bundle ID if required and keep automatic signing enabled. Pair your iPad, enable Developer Mode when prompted and run the scheme on it. Do not pass the unsigned CI overrides to this build. Free profiles expire after seven days. See [Apple account limits](https://developer.apple.com/help/account/basics/about-your-developer-account) and [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/).

[TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) requires a distribution-ready signed build and App Store Connect access. [Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/) requires a distribution certificate and a profile covering registered devices. Neither path is configured. No signing credentials, uploads to Apple or releases are part of these jobs. Keep private keys and account credentials out of this repository and chat.

Codex authored the Xcode project, shared scheme, unsigned device/archive and IPA packaging checks, simulator migration and these instructions. The personal competition authorship caveat below still applies.

## Playground backup · build 10

Open Emulsion.swiftpm in Swift Playground on iPadOS 17 or later. Start offline with the generated sample. To try the finish, set Exposure to +0.50, Contrast to +0.20, Highlight roll-off to 0.85, Grain to 0.55 and Halation to 0.75. Hold to compare, undo, redo, then Save. The eight looks reset the finish controls. Save recipe stores one local recipe including finish. The app has no service, tracking or paid dependency. Cloud-only Photos assets may need a download by the system.

## Rendering limits

- Opaque 8-bit SDR sRGB. Alpha composites onto black. The RGB layer peaks and tone curve are synthetic. No measured film response or vendor assets. Highlight roll-off extends the linear lookup range to 4 and bends display values above a variable knee after contrast. It cannot restore data missing in the input. Zero keeps the old clipped mapping.
- Halation uses a bright-pass mask in linear sRGB, a maximum 512 × 512 grid and three separable box passes. Warm spill is added before saturation. Grain is deterministic triangular monochrome noise weighted toward midtones at output pixel scale. These are stylized approximations. Preview and full size can differ in texture, small highlights and resampling.
- Full JPEG or PNG up to 50 MP is a software ceiling, not a device memory guarantee. Use Save preview PNG for a smaller file. The app renders new pixels and does not copy GPS metadata.
- The Python demo covers the base projection only. The iPad simulator additionally checks the old recipe decoder, a monotonic neutral gray ramp, at least four distinct levels in a previously clipped range, bounded repeatable grain, warm spill near a white edge, malformed input, rotated JPEG import, JPEG/PNG export, GPS removal and the history model. Smoke mode uses the actual editor render task to apply, undo and redo a finish and requires identical replay pixels before writing finish.png. The wide screenshot uses a forced viewport. This does not automate physical gestures, system pickers or the Files share sheet.
- Device gate before release: check rotation and Split View, touch grouping and keyboard, reopen a HEIC twice, cancel a large render, save and reopen both formats, share a preview, and measure peak memory on a large photo.

AI record: Codex authored the 1.0 candidate rendering changes, UI and reliability work, tests, CI and documentation. This is an AI-assisted tool, not a claim of individual student competition authorship.

## Original workflow

Experimental iPad film preview with an offline sample and interactive RGB sensitivity curves. The Studio model uses synthetic curves. No third-party film profiles are bundled.

- Open Emulsion.swiftpm in Swift Playground on iPad. Tap a look, adjust light and color, then expand Film Sensitivity to drag the individual layer peaks. Hold the image to compare and double-tap to switch fit or fill. The film and slider icons hide their panels. Recipes store all adjustments locally. Share exports the rendered preview (long edge up to 1024 px for imports). The Save menu re-renders the selected photo at its oriented dimensions (up to 50 MP, opaque 8-bit sRGB JPEG or PNG). The sample exports at 768 × 432. Verify memory use on a physical iPad before relying on large exports. Original files and EXIF metadata are not copied into the output.
- Desktop demo with Python 3, NumPy, Pillow and Tk installed: python preview.py
- Run python -m unittest -v test_preview for portable tests.
- The full probe.py and reference.py experiments require optional local profiles described below.
- Actions tests the synthetic model on Linux. The simulator uses the native Xcode project. The simulator checks three RGB reference values on the red wall (tolerance one code value) before producing a screenshot. No signing credentials or personal photos are required.

## 0.4 · Edit history

Use Undo / Redo or Command-Z / Shift-Command-Z. A slider, balance wheel or sensitivity drag counts as one edit. Applying a look, resetting or recalling a recipe also counts as one edit. New edits discard redo. Switching photos keeps the settings but clears the 50-step in-memory history. Saving a recipe and changing the view do not change history. Photos and rendered frames are never stored in the undo stack.

The simulator smoke test also checks 100 coalesced updates, undo and redo, no-op gestures, redo invalidation, the history limit, photo changes and byte-for-byte replay of edited pixels.

AI contribution record: Codex developed the prototype and tests and authored this iteration's history model, SwiftUI wiring, simulator assertions, branch CI condition and notes. This is an AI-assisted tool prototype, not a claim of independent competition authorship.

## 01 光谱采样实验

在发行包根目录执行 python Emulsion/probe.py。依赖 Python 3 和 NumPy。只读本地 2.0.0/host/engine/profiles，不复制配置。配置来自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，见各文件 metadata 和 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。

## 上游入口

- [Python process.py](https://github.com/andreavolpato/spektrafilm/blob/HEAD/src/spektrafilm/runtime/process.py) 将图像交给 SimulationPipeline.process。
- [C++ pipeline.cpp](https://github.com/JamesQiu2005/SpektraLab/blob/HEAD/engine/src/pipeline/pipeline.cpp) 的 Pipeline::build 检查 hanatos2025，计算 film_sensitivity，缓存 tc_lut_host_。不能用波长点数直接推断逐像素开销。
- [film_direct.cpp](https://github.com/JamesQiu2005/SpektraLab/blob/HEAD/engine/src/pipeline/film_direct.cpp) 是 Metal 胶片处理的主机侧实现。上述链接指向默认分支，未确认与本地 Windows 构建逐行一致。

## 方法与边界

将对数感光度取 10 的幂，缺失值按零处理。以 380–780 nm 的 5 nm 梯形积分为参照，各通道按等能白归一化。取每通道曝光比的 log2 绝对值，合并统计。宽带为 1000 组三个高斯基的随机混合，窄带为 281 个中心波长的高斯峰（标准差 6 nm，加 0.01 背景）。三款胶片中最坏的单通道误差如下。

| 点数 | 宽带最大 EV | 窄带最大 EV |
|---|---:|---:|
| 41 | 0.02233 | 0.10883 |
| 21 | 0.03036 | 1.06308 |

三基投影利用矩阵乘法结合律，仅验证固定基内的数值一致性。没有从照片估计光谱，没有模拟显影或相纸，也没有与上游成片比较。实验不能证明实际色差或设备性能。

## 下一步

在 Windows 先对同一组输入比较直接计算和查表插值，单列建表耗时与预览耗时。感光曲线变化时重建表。iPad 原型先使用内置样图，验证拖动曲线、刷新预览、离线重开。手机端性能和 Metal 路径待真机测量。

本阶段脚本和记录由 Codex 辅助生成，用于研究。参赛时保留 AI 使用记录及第三方来源说明。

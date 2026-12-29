# Emulsion 1.2 · iPad build 15

## Film stocks

The bottom strip compares Kodak Portra 400, Kodak Ektar 100, Fujifilm Pro 400H and ILFORD HP5 Plus. The first launch uses Portra 400 with Endura Proof 25%. Switching stocks preserves the current exposure and finish, and is a single undo step. Tap the square grid button or Compare four films in the panel to see the four full previews together. Change the print selector inside the grid to compare processing without changing edits. Tap a stock to commit the stock and balance together. Cancel discards the draft. The contact sheet uses the current input preview, independent of the small strip thumbnails, and is discarded when closed. Tap the current film name for the sensitivity and density graphs, approximation notes and source. Reset clears adjustments while keeping the chosen film and print mode. HP5 keeps color controls in memory for a return to color. Studio looks in the adjustment panel keeps the eight synthetic recipes, including the original editable layer peaks. Choosing a Studio look replaces the adjustments. Old recipes with no stock ID stay in Studio.

Three reduced color profiles, six optical print tables, a shared tone curve and direct test samples are derived from [spektrafilm by Andrea Volpato](https://github.com/andreavolpato/spektrafilm), © 2026. Modified for Emulsion by Codex. These derivatives remain [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). See [change log](Emulsion.swiftpm/FilmData/CHANGELOG.txt) and [license](Emulsion.swiftpm/FilmData/SPEKTRAFILM_LICENSE.txt). HP5 uses our separate fit to the [ILFORD technical sheet](https://www.ilfordphoto.com/amfile/file/download/file/1903/product/691/), pp. 1 and 5. Build 14 refits the HP5 characteristic and checks 13 held-out readings from the same printed curve. This measures digitization fidelity only. The app includes no SpektraLab product profile, branding or source code.

Codex implemented the 1.1 profile conversion, HP5 fit, UI, renderer and tests. For 1.2 Codex researched the reference, generated synthetic print tables, designed the print choice and SDR mapping, implemented Swift and desktop readers, tests, samples, CI and documentation. This is an AI-assisted tool. Retain this record and third-party notices. It does not establish independent contest authorship.

## Color print choices

- **Proof 25%** combines 75% of each film’s M/Y filter settings with 25% of the three-stock mean before simulating printing. The visible color cast includes that printing decision.
- **Neutral** uses the reference per-stock settings on the same Kodak Portra Endura paper. Balanced negatives can look very similar. Choose this when judging stock differences under neutral printing.
- **1.1** restores Build 14. Earlier saved stock recipes use this path automatically. Recipes without a stock keep Studio. HP5 ignores the selected color print and remembers it when returning to color.

The 1.2 options use deterministic 49³ tables generated using a pinned external spektrafilm runtime. A shared SDR adjustment helps avoid applying the entire paper contrast curve twice. Both modes use the same relative EV, no automatic scene metering and no stock-specific saturation control. See [PRINT.md](PRINT.md) for the source, limits, reproduction and verification steps.

## Build 14 conversion and HP5

- Each layer has 81 points from 380 to 780 nm, 5 nm apart. The three color negatives use base-10 log sensitivity. The HP5 fit uses relative heights of a tungsten wedge and a single characteristic. ISO is descriptive because the input is treated as already metered.
- Decode sRGB and distribute each primary with normalized Gaussian weights centered at 620, 535 and 430 nm, width 26 nm. An equal-energy reference and trapezoidal integration give each layer a weighted exposure. Projection is precomputed because the basis is fixed.
- Add EV in exposure space. Interpolate each negative density on a 256-point axis from −3 to +4 relative log exposure, centered on 18% gray. A running maximum removes slight reversals at the data tails. A common display conversion per channel maps the density difference to a positive. With layer slope k, F(D) = 10^(k·(D−Dmin)) − 1. The positive linear value is 0.003 + 0.177·F(D)/F(Dmid). The color slopes are 1.76, 1.87 and 1.57 for **all** three color negatives. The monochrome slope is 1.54. The sRGB encoding, contrast and shoulder follow. Film finishes are optional.
- This is an RGB approximation with an invented display conversion. There is no measured scanner or optical print calibration, spectral scene recovery, dye transmission, developer kinetics or full SpektraLab pipeline. A numerical match with the independent reference measures implementation consistency only.

## Daily builds

Open Emulsion.xcodeproj in Xcode 27 or use GitHub Actions → Emulsion checks → Run workflow → iteration/emulsion-spectral-print. The workflow on this branch also runs on push. No changes to main are needed to build this branch. Select the branch explicitly when dispatching.

- Device: bash device.sh builds Release for generic iOS with the iPhoneOS SDK, arm64 and iPad family 2. The runner checks the Xcode major version and records the toolchain, SDK and commit. The xcode-27 runner can receive patch updates.
- Download Emulsion-iPadOS-arm64-Release-UNSIGNED within 14 days. Unzip the Actions wrapper, then unpack the inner .xcarchive.zip on a Mac. verification.txt gives the SHA-256 of the inner ZIP. The workflow reopens that ZIP and checks the Mach-O platform, CPU, bundle metadata and absence of signing. This archive cannot be installed directly. Changing the extension to .ipa will not sign it.
- Windows: download the separate Emulsion-iPadOS-IPA-UNSIGNED artifact and extract the outer ZIP once. Run Get-FileHash .\Emulsion-iPadOS-arm64-Release-UNSIGNED.ipa -Algorithm SHA256 in PowerShell and compare with the .sha256 file before signing. The IPA wraps Payload/Emulsion.app from this same checked device archive. It still needs authorized signing and provisioning before installation. CI verifies the unpacked files against the archive, checks platform and permissions, and reports any bundled extensions. No signing accounts or profiles enter CI. Requested retention is 60 days, subject to repository limits.
- Regression: bash simulator.sh builds the shared native scheme in optimized Debug and launches the sample on an iPad simulator. On local macOS set RUNNER_TEMP to a writable temporary directory. The ipad-preview artifact contains preview.png, landscape.png, finish.png, stocks.png, comparison.png, neutral.png, curves.png, mono.png, film.rgb, print.rgb and film-report.txt. The separate Linux job runs the film and Studio reference checks.
- Backup: Emulsion-playground contains the Swift Playground sources and FilmData resources. Both targets use App.swift, Studio.swift, PhotoIO.swift, FilmStock.swift and FilmInfo.swift directly. Keep project target membership in sync when adding files. Package.swift stays outside the native target.

## Run on your iPad

For personal development on a trusted Mac, sign in to Xcode yourself, choose Emulsion → Signing & Capabilities, select your Personal Team, use an available unique bundle ID if required and keep automatic signing enabled. Pair your iPad, enable Developer Mode when prompted and run the scheme on it. Do not pass the unsigned CI overrides to this build. Free profiles expire after seven days. See [Apple account limits](https://developer.apple.com/help/account/basics/about-your-developer-account) and [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/).

[TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) requires a distribution-ready signed build and App Store Connect access. [Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/) requires a distribution certificate and a profile covering registered devices. Neither path is configured. No signing credentials, uploads to Apple or releases are part of these jobs. Keep private keys and account credentials out of this repository and chat.

Codex authored the Xcode project, shared scheme, unsigned device/archive and IPA packaging checks, simulator migration and these instructions. The personal competition authorship caveat below still applies.

## Playground backup · build 15

Open Emulsion.swiftpm in Swift Playground on iPadOS 17 or later. Start offline with the generated sample. To try the finish, set Exposure to +0.50, Contrast to +0.20, Highlight roll-off to 0.85, Grain to 0.55 and Halation to 0.75. Hold to compare, undo, redo, then Save. The eight legacy Studio looks reset the finish controls. Save recipe stores one local recipe including finish. The app has no service, tracking or paid dependency. Cloud-only Photos assets may need a download by the system.

## Rendering limits

- Opaque 8-bit SDR sRGB. Alpha composites onto black. The two new optical print modes model the negative, paper and scan through lookup tables with a shared 0.97 safety knee. Highlight roll-off after contrast remains optional. The 1.1 and HP5 paths start their shoulder at 0.91. Studio keeps the older synthetic curves. No mode recovers clipped inputs or a lost spectrum.
- Halation uses a bright-pass mask in linear sRGB, a maximum 512 × 512 grid and three separable box passes. Spill is warm on color stocks and neutral on HP5 Plus. Grain is deterministic triangular monochrome noise weighted toward midtones at output pixel scale. These are stylized approximations. Preview and full size can differ in texture, small highlights and resampling.
- Full JPEG or PNG up to 50 MP is a software ceiling, not a device memory guarantee. Use Save preview PNG for a smaller file. The app renders new pixels and does not copy GPS metadata.
- The Python demo covers stock choice, the three print options, exposure and the base projection. The iPad simulator additionally checks the old recipe decoder, a monotonic neutral gray ramp, at least four distinct levels in a previously clipped range, bounded repeatable grain, warm spill near a white edge, malformed input, rotated JPEG import, JPEG/PNG export, GPS removal and the history model. Smoke mode uses the actual editor render task to apply, undo and redo a finish and requires identical replay pixels before writing finish.png. It compares the active tile to the preview byte for byte before and after editing, checks that cancel leaves history unchanged, switches to HP5 Plus through the comparison view, and checks that undo restores the edited color frame. For 1.1 and HP5, the independent verifier integrates the 81-sample spectrum of 768 patches at five exposures for each stock and limits the Swift output error to one 8-bit code value. For the optical prints a second oracle compares 23,040 pixels to direct reference calls. The wide screenshot uses a forced viewport. This does not automate physical gestures, system pickers or the Files share sheet.
- Device gate before release: check rotation and Split View, touch grouping and keyboard, reopen a HEIC twice, cancel a large render, save and reopen both formats, share a preview, and measure peak memory on a large photo.

AI record: Codex authored the 1.0 candidate rendering changes, UI and reliability work, tests, CI and documentation. This is an AI-assisted tool, not a claim of individual student competition authorship.

## Local checks

- Run `python -m unittest -v test_preview test_print` and `python reference.py` with Python, NumPy, Pillow and Tk. All four stock profiles are installed in the checkout. Run `python preview.py` for the desktop demonstration.
- Run `python verify_swift.py film.rgb print.rgb` on an extracted simulator artifact using only the Python standard library.
- Run `bash simulator.sh` or `bash device.sh` on macOS with Xcode 27. A native simulator screenshot and a forced 980 × 700 pt editor viewport are captured separately.
- Hold the photo to compare. Double tap to toggle fit/fill. Share uses a preview of up to 1024 px on its long edge. Save renders at the oriented input dimensions. The offline sample is 768 × 432.

## 0.4 · Edit history

Use Undo / Redo or Command-Z / Shift-Command-Z. A slider, balance wheel or sensitivity drag counts as one edit. Applying a look, resetting or recalling a recipe also counts as one edit. New edits discard redo. Switching photos keeps the settings but clears the 50-step in-memory history. Saving a recipe and changing the view do not change history. Photos and rendered frames are never stored in the undo stack.

The simulator smoke test also checks 100 coalesced updates, undo and redo, no-op gestures, redo invalidation, the history limit, photo changes and byte-for-byte replay of edited pixels.

AI contribution record: Codex developed the prototype and tests and authored this iteration's history model, SwiftUI wiring, simulator assertions, branch CI condition and notes. This is an AI-assisted tool prototype, not a claim of independent competition authorship.

## 历史实验 · probe.py（另需外部配置）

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

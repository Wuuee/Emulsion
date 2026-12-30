# Emulsion 1.4 · iPad build 19

在 iPad 上从照片或文件建立项目，先校正镜头和构图，再挑选胶片、调整印相，最后导出到文件。编辑在本机完成，不需要 Emulsion 账号。原件保持不变。适用 iPadOS 17 或更高版本。

## 1.4 的三个变化

- **Kodak Gold 200** 加入底部胶片栏。点顶栏网格，同时查看构图一致的未调色原图与五款胶片。色彩配置来自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm)，属于社区近似模拟，见[成像说明](PRINT.md)。
- **裁切与旋转** 在顶栏裁切图标内。拖四角改变范围，拖框内移动，支持自由比例、1:1、3:2、4:3、4:5、16:9、2:3、3:4 和 9:16。左右按钮每次转 90°，校平范围 ±45°。旋转时裁切框跟随主体。点数值归零，点「完整画面」撤掉裁切并解锁比例。窄窗口从「更多」进入。
- **镜头校正** 位于同一工具的「镜头」页。对支持的 RAW，按 [Core Image 的能力报告](https://developer.apple.com/documentation/coreimage/cirawfilter/islenscorrectionsupported)显示系统自动校正开关，默认沿用解码器设置。手动畸变与暗角补偿可用于已显影图和 RAW。用网格对齐建筑边缘，点「查看校正前」比较镜头效果。

「取消」丢弃草稿，「完成」只占一次撤销。两个工具页各自重置。单张照片的构图会随项目保存，切换胶片或套用配方不会替换构图。分割线、长按和六格对比中的原图指同一构图下的未调色画面。导出菜单显示裁切后的实际像素尺寸。卸载或换签名之前请保留原件和导出的作品。

Build 18 完成以上三项功能。Build 19 增加设置里的「隐私与本机文件」和隐私清单，保留相同的胶片表、成像代码和项目格式。

[1.4 私测说明及发布前检查](RELEASE-1.4.md)

## 使用方式

- 启动进入本机项目库。首次启动为空，可选「从照片选择」或「从文件导入」。系统只把选中的资源交给 App。云端文件可能由系统下载。
- 点项目缩略图继续编辑。左上角返回项目，右上角齿轮可以切换跟随系统、简体中文和英文。小窗口的设置收在更多菜单中。选择其他照片会新建项目。
- 项目保存一份原始文件、缩略图和最后一次调整。编辑历史只在本次打开期间保留。项目位于 App 私有目录，排除系统备份。卸载、换签名导致换容器或删除项目前，请先保留原片和导出的效果图。
- 双指缩放，放大后移动查看细节，双击放大或复位。点工具栏的分割图标后，左边为原图，右边为调整图。拖动中线改变分割位置，长按画面临时看原图。导出始终使用完整的调整结果。
- 六格对比位于顶栏，胶片资料在调整面板的胶片名称旁。「试印 25%」和「中性」沿用 1.2 的光谱印相表。工作室保留自定义配方。
- RAW 为实验性功能。索尼 α7C II (ILCE-7CM2) 请通过「文件」选取 .ARW 原片。导入后项目卡片应显示 ARW。选择同名 JPEG 只会处理 JPEG。实际支持受相机、格式及 iPadOS 版本影响。可按下文的真机检查清单测试。

## Library, editing and privacy

Projects live in Application Support/Projects on the device. Import writes the selected bytes, an ungraded thumbnail and a small JSON recipe into a staging directory before publishing it. Adjustments replace the JSON atomically. Gallery covers render the current recipe against the thumbnail. Cards support rename and confirmed deletion. Deleting a project removes only its local copy. Unreadable entries are left in place and reported individually by count. The local project directory is excluded from backup. This app does not upload or synchronize images.

There are no sample projects on a normal launch. The small synthetic test scene is compiled for the simulator only, behind the explicit smoke-test argument, in a separate temporary directory. No personal photographs are included in this repository, the device archive or the regression jobs. To test a photograph privately, import it locally, open the film grid and remove the test project afterwards.

Pinch to zoom up to 8×. Double-tap zooms in or fits the image. The two views of the image share one scroll view. A split starts halfway across the visible photo, with the original on the left. Holding the photo temporarily reveals the original. Dragging an adjustment runs a coalescing 512 px preview worker. Releasing it recomputes a preview of up to 2048 px from the larger input, refreshes the strip, and enables export only when the active recipe matches the completed frame. Export reads the original file. Spatial grain and halation can change slightly between render sizes.

### Release privacy review

Settings describes selected photos, original metadata, local storage, deletion, sharing and external references. The [privacy manifest](Emulsion.swiftpm/PrivacyInfo.xcprivacy) declares the app's own preferences (language and saved colour recipe) under UserDefaults CA92.1. It records no tracking or data collected by the developer in this build. CI validates the packaged manifest and opens the notice in both languages. Codex assisted with these checks and the text. Re-evaluate declarations when dependencies, services, links or data usage change. The notice is available locally. No public policy URL has been configured.

## RAW import · experimental

Use Files for camera originals. Photos can deliver a processed image from an edited asset or a paired RAW+JPEG, even when requesting the current representation. Recognized RAW files use [CIRAWFilter](https://developer.apple.com/documentation/coreimage/cirawfilter) with the system defaults, unless a supported lens correction is explicitly toggled. The output is converted to SDR sRGB before the existing film model. This does not provide a scene-linear RAW grading or camera calibration workflow. Decoder availability varies by iPadOS and camera. See [Apple's supported camera list](https://support.apple.com/127493) for an example by OS release. Unsupported files should fail cleanly. Verify a representative original from your camera on the target iPad, including white balance, rotation, resolution and memory use.

### Sony α7C II

The source format is checked when importing a camera original and when reopening the stored bytes. The model badge comes from TIFF camera metadata. A rendered JPEG from the same camera is not an ARW. Choose an actual .ARW in Files, especially for RAW+JPEG pairs. Sony lists [uncompressed, lossless L/M/S, and compressed modes](https://helpguide.sony.net/ilc/2360/v1/en/contents/0404I_raw_file_type.html). A supported camera does not guarantee support for every mode.

Build 17 reads the camera identity from a bounded TIFF directory when ImageIO omits Model. It requires the matching make, exact camera model and a SubIFD pointer for this fallback. The sensor data is still decoded by Core Image. Reopening a Build 16 ARW can repair its missing badge while preserving the original, edit and modification date. JPEG and DNG files renamed to .ARW are rejected.

A private simulator check is opt-in on pushes tagged [a7c2]. It requests two original files offered for evaluation by their respective publishers, directly from their sites on the temporary runner. Both have a 7040 × 4688 Bayer plane and a 7008 × 4672 default crop.

| Test ID | Source | Storage |
| --- | --- | --- |
| 9001 | [Photography Blog, Sony α7C II review, first ARW](https://www.photographyblog.com/reviews/sony_a7c_ii_review), © Photo 360 Ltd. | Uncompressed, TIFF Compression 1 |
| 9002 | [dkamera.de, Sony Alpha 7C II, first RAW](https://www.dkamera.de/testbericht/sony-alpha-7c-ii/beispielaufnahmen.html) | Sony compressed, TIFF Compression 32767 |

The sample URLs and original hashes are in tests/sony_probe.py. If neither file is available, the script tries public-domain [raw.pixls.us originals indexed by RAWSnap](https://rawsnap.org/cameras/sony-a7c-ii). The check does not display, commit, archive or redistribute the camera files or renderings. It exercises the import function called after Files selection, identity of the saved bytes, camera and format detection, badge repair, a film render, full-size JPEG export and read-back. It also applies the Gold 200 print, a 90° turn, a 1.25° level, a radial adjustment and corner compensation to a half-width, half-height region and verifies the resulting 2336 × 3504 JPEG. With the Build 18 simulator, 9001 only offered manual correction and 9002 allowed the RAW lens toggle. This is specific to each file and runtime. See sony-check.txt and the download log for each mode. Missing data and decoder rejection are reported separately. The synthetic DNG is an independent check. Default builds use no remote fixtures. Codex added the identity fallback and these checks, including a normal first launch, pan and zoom with the split visible.

## Image geometry

A project stores an optional normalized crop, ratio lock, quarter turns, fine angle, radial correction, corner gain and optional RAW lens override. Missing values in pre-1.4 projects retain the old output. Geometry is applied after decoding and before film. Quarter turns use integer sample addresses. Leveling fills the canvas, and an inverse radial map plus bilinear sampling in linear sRGB combines manual lens correction and leveling. Extreme settings may narrow the field of view or soften details. The manual tool uses a generic radial model without a camera or lens database. Corner gain is relative to the centre, up to ±2 EV at the lens field corner. A RAW correction override uses the system decoder only when available. Original file formats, 50 MP source limit and SDR output restrictions still apply.

The full-resolution export always starts at the original bytes. The editor caches the framed preview and its small draft separately, so adjusting film does not repeat the spatial pass. Project covers can cache an extra reduced thumbnail when a RAW lens override is selected. No original bytes or geometry enter shared colour recipes. Resetting film adjustments keeps framing. Tap Reset in each of the two framing tabs to clear their respective settings.

## Film stocks

The bottom strip compares Kodak Portra 400, Kodak Ektar 100, Fujifilm Pro 400H, Kodak Gold 200 and ILFORD HP5 Plus. Each new project starts with Portra 400 with Endura Proof 25%. Switching stocks preserves the current exposure and finish, and is a single undo step. Tap the square grid button in the toolbar to see the five stocks and their aligned ungraded input together. Change the print selector inside the grid to compare processing without changing edits. Tap a stock to commit the stock and balance together. Cancel discards the draft. The contact sheet uses a preview up to 1024 px, independent of the small strip thumbnails, and is discarded when closed. Tap the current film name for the sensitivity and density graphs, approximation notes and source. Reset clears adjustments while keeping the chosen film and print mode. HP5 keeps color controls in memory for a return to color. The Studio section in the adjustment panel keeps the eight synthetic recipes, including the original editable layer peaks. Choosing a Studio look replaces the adjustments. Old recipes with no stock ID stay in Studio.

Four reduced color profiles, eight optical print tables, a shared tone curve and direct test samples are derived from [spektrafilm by Andrea Volpato](https://github.com/andreavolpato/spektrafilm), © 2026. Modified for Emulsion by Codex. These derivatives remain [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). See [change log](Emulsion.swiftpm/FilmData/CHANGELOG.txt) and [license](Emulsion.swiftpm/FilmData/SPEKTRAFILM_LICENSE.txt). HP5 uses our separate fit to the [ILFORD technical sheet](https://www.ilfordphoto.com/amfile/file/download/file/1903/product/691/), pp. 1 and 5. Build 14 refits the HP5 characteristic and checks 13 held-out readings from the same printed curve. This measures digitization fidelity only. The app includes no SpektraLab product profile, branding or source code.

Codex implemented the 1.1 profile conversion, HP5 fit, UI, renderer and tests. For 1.2 Codex researched the reference, generated synthetic print tables, designed the print choice and SDR mapping, implemented Swift and desktop readers, tests, samples, CI and documentation. This is an AI-assisted tool. Retain this record and third-party notices. It does not establish independent contest authorship. For 1.3, Wuuee supplied device feedback and feature priorities. Codex implemented the project library, language controls, zoom and split preview, live rendering, system RAW and image import paths, validation and test automation. The app icon was intentionally left unchanged. For 1.4 Wuuee prioritized the three features. Codex implemented geometry, the correction interface, RAW capability checks, the Gold 200 adaptation and bake, project persistence, tests, documentation and release preparation. This record applies to a personal tool and does not establish independent competition authorship.

## Color print choices

- **Proof 25%** combines 75% of each film’s M/Y filter settings with 25% of the fixed mean of Portra 400, Ektar 100 and Pro 400H before simulating printing. The visible color cast includes that printing decision.
- **Neutral** uses the reference per-stock settings on the same Kodak Portra Endura paper. Balanced negatives can look very similar. Choose this when judging stock differences under neutral printing.
- **1.1** restores Build 14. Earlier saved stock recipes use this path automatically. Recipes without a stock keep Studio. HP5 ignores the selected color print and remembers it when returning to color.

The 1.2 options use deterministic 49³ tables generated using a pinned external spektrafilm runtime. A shared SDR adjustment helps avoid applying the entire paper contrast curve twice. Both modes use the same relative EV, no automatic scene metering and no stock-specific saturation control. See [PRINT.md](PRINT.md) for the source, limits, reproduction and verification steps.

## Build 14 conversion and HP5

- Each layer has 81 points from 380 to 780 nm, 5 nm apart. The four color negatives use base-10 log sensitivity. The HP5 fit uses relative heights of a tungsten wedge and a single characteristic. ISO is descriptive because the input is treated as already metered.
- Decode sRGB and distribute each primary with normalized Gaussian weights centered at 620, 535 and 430 nm, width 26 nm. An equal-energy reference and trapezoidal integration give each layer a weighted exposure. Projection is precomputed because the basis is fixed.
- Add EV in exposure space. Interpolate each negative density on a 256-point axis from −3 to +4 relative log exposure, centered on 18% gray. A running maximum removes slight reversals at the data tails. A common display conversion per channel maps the density difference to a positive. With layer slope k, F(D) = 10^(k·(D−Dmin)) − 1. The positive linear value is 0.003 + 0.177·F(D)/F(Dmid). The color slopes are 1.76, 1.87 and 1.57 for **all** four color negatives. The monochrome slope is 1.54. The sRGB encoding, contrast and shoulder follow. Film finishes are optional.
- This is an RGB approximation with an invented display conversion. There is no measured scanner or optical print calibration, spectral scene recovery, dye transmission, developer kinetics or full SpektraLab pipeline. A numerical match with the independent reference measures implementation consistency only.

## Daily builds

Open Emulsion.xcodeproj in Xcode 27 or use GitHub Actions → Emulsion checks → Run workflow → main. The main and iteration/emulsion-ipad-workspace branches both run the full suite on push.

- Device: bash device.sh builds Release for generic iOS with the iPhoneOS SDK, arm64 and iPad family 2. The runner checks the Xcode major version and records the toolchain, SDK and commit. The xcode-27 runner can receive patch updates.
- Download Emulsion-iPadOS-arm64-Release-UNSIGNED within 14 days. Unzip the Actions wrapper, then unpack the inner .xcarchive.zip on a Mac. verification.txt gives the SHA-256 of the inner ZIP. The workflow reopens that ZIP and checks the Mach-O platform, CPU, bundle metadata and absence of signing. This archive cannot be installed directly. Changing the extension to .ipa will not sign it.
- Windows: download the separate Emulsion-iPadOS-IPA-UNSIGNED artifact and extract the outer ZIP once. Run Get-FileHash .\Emulsion-iPadOS-arm64-Release-UNSIGNED.ipa -Algorithm SHA256 in PowerShell and compare with the .sha256 file before signing. The IPA wraps Payload/Emulsion.app from this same checked device archive. It still needs authorized signing and provisioning before installation. CI verifies the unpacked files against the archive, checks platform and permissions, and reports any bundled extensions. No signing accounts or profiles enter CI. Requested retention is 60 days, subject to repository limits.
- Simulator checks use bash simulator.sh to run a deterministic fixture and bash interactions.sh for XCUITest. Set RUNNER_TEMP to the same writable temporary directory for both commands. The ipad-preview artifact includes the empty library, a project, settings, the editor, a split, stock comparisons, detail views, PNG exports and pixel fixtures. The ipad-interactions artifact contains native test screenshots. The separate Linux job runs the film and Studio reference checks.
- Emulsion-playground contains the shared Swift sources and FilmData resources. Package.swift stays outside the native target. EmulsionUITests stays outside the shipped app.

## Run on your iPad

For personal development on a trusted Mac, sign in to Xcode yourself, choose Emulsion → Signing & Capabilities, select your Personal Team, use an available unique bundle ID if required and keep automatic signing enabled. Pair your iPad, enable Developer Mode when prompted and run the scheme on it. Do not pass the unsigned CI overrides to this build. Free profiles expire after seven days. See [Apple account limits](https://developer.apple.com/help/account/basics/about-your-developer-account) and [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/).

[TestFlight](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) requires a distribution-ready signed build and App Store Connect access. [Ad Hoc](https://developer.apple.com/help/account/provisioning-profiles/create-an-ad-hoc-provisioning-profile/) requires a distribution certificate and a profile covering registered devices. Neither path is configured. No signing credentials, uploads to Apple or releases are part of these jobs. Keep private keys and account credentials out of this repository and chat.

Codex authored the Xcode project, shared scheme, unsigned device/archive and IPA packaging checks, simulator migration and these instructions. The personal competition authorship caveat below still applies.

## Playground backup · build 19

Open Emulsion.swiftpm in Swift Playground on iPadOS 17 or later. Import a local photo first. To try the finish, set Exposure to +0.50, Contrast to +0.20, Highlight roll-off to 0.85, Grain to 0.55 and Halation to 0.75. Hold to compare, undo, redo, then Save. The eight legacy Studio looks reset the finish controls. Save recipe stores one local recipe including finish. The app has no service, tracking or paid dependency. Cloud-only Photos assets may need a download by the system.

## Rendering limits

- Opaque 8-bit SDR sRGB. Alpha composites onto black. The two optical print modes model the negative, paper and scan through lookup tables with a shared 0.97 safety knee. Highlight roll-off after contrast remains optional. The 1.1 and HP5 paths start their shoulder at 0.91. Studio keeps the older synthetic curves. No mode recovers clipped inputs or a lost spectrum.
- Halation uses a bright-pass mask in linear sRGB, a maximum 512 × 512 grid and three separable box passes. Spill is warm on color stocks and neutral on HP5 Plus. Grain is deterministic triangular monochrome noise weighted toward midtones at output pixel scale. These are stylized approximations. Preview and full size can differ in texture, small highlights and resampling.
- Full JPEG or PNG up to 50 MP is a software ceiling, not a device memory guarantee. Use Save preview PNG for a smaller file. The app renders new pixels and does not copy GPS metadata.
- The Python demo covers stock choice, the three print options, exposure and the base projection. The iPad simulator additionally checks the old recipe decoder, a monotonic neutral gray ramp, at least four distinct levels in a previously clipped range, bounded repeatable grain, warm spill near a white edge, malformed input, rotated JPEG import, JPEG/PNG export, GPS removal and the history model. Smoke mode uses the actual editor render task to apply, undo and redo a finish and requires identical replay pixels before writing finish.png. It compares the active tile to the preview byte for byte before and after editing, checks that cancel leaves history unchanged, switches to HP5 Plus through the comparison view, and checks that undo restores the edited color frame. For 1.1 and HP5, the independent verifier integrates the 81-sample spectrum of 768 patches at five exposures for each stock and limits the Swift output error to one 8-bit code value. For the optical prints a second oracle compares 30,720 pixels to direct reference calls. The smoke screenshot uses a forced wide viewport. XCUITest separately exercises the running app under rotation. Physical multitouch and the Files share sheet still need on-device checks.
- Device gate before release: check rotation and Split View, touch grouping and keyboard, reopen a HEIC twice, cancel a large render, save and reopen both formats, share a preview, and measure peak memory on a large photo.

AI record: Codex authored the 1.0 candidate rendering changes, UI and reliability work, tests, CI and documentation. This is an AI-assisted tool, not a claim of individual student competition authorship.

## Local checks

- Run `python -m unittest -v test_preview test_print` and `python reference.py` with Python, NumPy, Pillow and Tk. All five stock profiles are installed in the checkout. Run `python preview.py` for the desktop demonstration.
- Run `python verify_swift.py film.rgb print.rgb` on an extracted simulator artifact using only the Python standard library.
- Run `bash simulator.sh && bash interactions.sh` or `bash device.sh` on macOS with Xcode 27. Smoke checks capture the native simulator and a separate 980 × 700 pt editor viewport.
- Try both landscape and portrait. Drag the split across the zoomed image. Long press away from the split and release. Switch languages during an edit. Confirm the same film and exposure after leaving and reopening the project.

## Edit history

Use Undo / Redo or Command-Z / Shift-Command-Z. A slider, balance wheel or sensitivity drag counts as one edit. Applying a look, resetting or recalling a recipe also counts as one edit. New edits discard redo. Each photo has its own settings. Closing an editor clears its 50-step in-memory history. Saving a recipe and changing the view do not change history. Photos and rendered frames are never stored in the undo stack.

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

# Emulsion

Experimental iPad film preview with an offline sample and interactive RGB sensitivity curves. The Studio model uses synthetic curves. No third-party film profiles are bundled.

- Open Emulsion.swiftpm in Swift Playground on iPad. Tap a look, adjust light and color, then expand Film Sensitivity to drag the individual layer peaks. Hold the image to compare and double-tap to switch fit or fill. The film and slider icons hide their panels. Recipes store all adjustments locally. Share exports the rendered preview (long edge up to 1024 px for imports). The Save menu re-renders the selected photo at its oriented dimensions (up to 50 MP, opaque 8-bit sRGB JPEG or PNG). The sample exports at 768 × 432. Verify memory use on a physical iPad before relying on large exports. Original files and EXIF metadata are not copied into the output.
- Desktop demo with Python 3, NumPy, Pillow and Tk installed: python preview.py
- Run python -m unittest -v test_preview for portable tests.
- The full probe.py and reference.py experiments require optional local profiles described below.
- Actions tests the synthetic model on Linux. Manual runs and pushes to main with [ipad] in the commit message request an Xcode 27 simulator build. The simulator checks three RGB reference values on the red wall (tolerance one code value) before producing a screenshot. No signing credentials or personal photos are required.

## 0.4 · Edit history

Use Undo / Redo or Command-Z / Shift-Command-Z. A slider, balance wheel or sensitivity drag counts as one edit. Applying a look, resetting or recalling a recipe also counts as one edit. New edits discard redo. Switching photos keeps the settings but clears the 50-step in-memory history. Saving a recipe and changing the view do not change history. Photos and rendered frames are never stored in the undo stack.

The simulator smoke test also checks 100 coalesced updates, undo and redo, no-op gestures, redo invalidation, the history limit, photo changes and byte-for-byte replay of edited pixels. The [ipad] push check also runs on the iteration/emulsion-04-history branch.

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

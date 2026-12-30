# About Emulsion


**1.4 · Build 19**　｜　iPadOS 17+　｜　简体中文 / English

[获取构建](#获取构建) · [成像原理](PRINT.md) · [版本说明与私测清单](RELEASE-1.4.md) · [反馈问题](../../issues)

## 从一张照片开始

1. **导入**　首次打开是空的项目库。从「照片」选择图片，或从「文件」导入原片。点项目封面可以继续上次的编辑。
2. **调整构图**　打开顶栏的裁切工具，在「镜头」里对照网格修正畸变和暗角。切回「裁切」，拖动四角取景，或锁定比例。支持左右旋转 90° 和 ±45° 校平。点「完成」后，整次构图调整可以一步撤销。
3. **挑选胶片**　点顶栏网格，对比原图和五款胶片。轻点其中一张回到编辑器，再微调曝光、对比度、色彩、颗粒和光晕。切换胶片或套用配方时会保留当前照片的构图。
4. **检查细节**　双指放大，拖动平移，双击复位。点前后对比按钮，拖动中线，左侧看原图，右侧看调色结果。长按照片可暂时查看原图，松开恢复。
5. **导出**　从「全分辨率」选择 JPEG 或 PNG，菜单会显示裁切后的实际尺寸。只想快速分享时可以保存预览图。

> **为什么分割线两边的构图一样？** 这里的「原图」保留相同的几何校正和裁切，方便逐处对比调色。要单独检查镜头校正，请进入「镜头」并点「查看校正前」。

## 胶片与印相

| 类型 | 胶片 |
| --- | --- |
| 彩色负片 | Kodak Portra 400 · Kodak Ektar 100 · Kodak Gold 200 · Fujifilm Pro 400H |
| 黑白负片 | ILFORD HP5 Plus 400 |

彩色负片可以从两种印相方式开始试。找一张有白墙、灰色路面或云层的照片，保持曝光不变，切换同一款胶片的印相方式，观察中性色的变化。

- **中性**　每款胶片使用各自的参考滤色设定，适合先比较反差和颜色。
- **试印 25%**　把各款胶片的品红、黄色滤色量向固定参考均值靠近四分之一，让印相偏色更容易看出来。25% 指滤色参数的移动幅度，与效果透明度无关。

点胶片名称旁的 **ⓘ** 可看曲线和来源。彩色模型将负片、相纸和扫描过程预计算为 49³ 查找表，设备端通过插值生成结果。HP5 Plus 使用独立拟合的黑白模型。颗粒和光晕为额外的模拟效果，预览与大图的细节可能略有不同。

## RAW 与导出限制
*当前仅针对Sony α7C II 的ARW进行了适配。*

**Sony α7C II 用户**　请先解压文件，再通过「文件」选取 `.ARW` 原片。导入后检查项目卡片上的 **ARW** 标记。拍摄 RAW + JPEG 时，从「照片」选取的可能是已经显影的版本。

RAW 导入仍在测试。解码和自动镜头校正取决于相机、压缩方式、文件及 iPadOS 版本。只有系统报告支持当前原片时，才显示自动校正开关。普通照片和可解码的 RAW 都能使用手动畸变与暗角补偿。

[Build 19 模拟器测试](https://github.com/Wuuee/Emulsion/actions/runs/52746385480)中，两份公开的 α7C II 原片都通过了解码、项目重开、校正、旋转裁切和导出检查，其中一份支持系统自动校正。其他镜头、压缩模式和实体设备仍需分别验证。

输出为 **8 位 SDR sRGB**。原片超过 5000 万像素时仅支持预览导出。全尺寸处理还受设备内存和可用空间限制。

## 项目与隐私

Emulsion 在本机保存导入文件的副本、缩略图和最近的调整参数。原件不变，删除项目也不会删除「照片」或「文件」中的原件。撤销历史仅在当前编辑会话中保留。

- 无广告、分析或跟踪服务。应用不向开发者上传照片。选择云端文件时，系统可能先下载原件。
- 导入的副本可能含拍摄位置。导出的 JPEG 和 PNG 不复制原片 GPS 标签。
- 在「设置 → 隐私与本机文件」中可离线查看详细说明，也可在设置中切换语言。

**项目目录不参与系统备份。** 删除 App、更换签名身份或迁移设备前，请另存原件并导出重要作品。

## 获取构建

当前提供开发测试构建。访问私有仓库的构建产物需要相应权限。

1. 打开 [GitHub Actions](../../actions/workflows/checks.yml)，选择成功完成设备构建的运行记录。
2. 在 **Artifacts** 下载 `Emulsion-iPadOS-IPA-UNSIGNED`，解压外层 ZIP 得到 IPA。
3. 这是供 iPad 使用的 **未签名 arm64 设备包**。安装前需要有效签名和设备授权。覆盖更新时请保持原有签名团队和应用标识，不要先卸载旧版。

有 Mac 也可用 Xcode 打开 [Emulsion.xcodeproj](Emulsion.xcodeproj)，选择自己的开发团队和 iPad 后运行。[Swift Playground](Emulsion.swiftpm) 与 Xcode 工程共用源码。

<details>
<summary>开发与测试</summary>

[工作流](.github/workflows/checks.yml) 分别执行 Python 数值回归、iPad 模拟器测试和设备归档。使用与 CI 相同的 Python 检查时，请先安装 NumPy、Pillow 和 Tkinter。

```bash
python3 -m unittest -v test_preview test_print
python3 reference.py
```

- [模拟器检查](simulator.sh) · [交互测试](EmulsionUITests) · [设备打包](device.sh)
- [成像模型与复现方法](PRINT.md) · [历史实验、项目格式与早期测试记录](https://github.com/Wuuee/Emulsion/blob/dcf19bbe17254fb75da369532c102fbca19d93ce/README.md)

反馈问题时请注明 iPad 型号、系统版本、文件格式和复现步骤。RAW 问题可补充相机、镜头及压缩方式。请勿提交私人原片、账号信息或签名凭据。

</details>

## 来源与致谢

彩色胶片配置和印相表改编自 Andrea Volpato 的 [spektrafilm](https://github.com/andreavolpato/spektrafilm/tree/3bb2c2d2801ff68b92019cf1dbcbb133d60832bc)，© 2026 Andrea Volpato。相关衍生数据沿用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。详见[数据来源与修改记录](Emulsion.swiftpm/FilmData/CHANGELOG.txt)和[许可全文](Emulsion.swiftpm/FilmData/SPEKTRAFILM_LICENSE.txt)。

HP5 Plus 模型依据 ILFORD 技术资料独立拟合。胶片名称用于标明模拟对象，效果未经厂商认证，实际成片也会随曝光、冲洗和扫描条件变化。

And thanks to 6.3 Astra Persistent.
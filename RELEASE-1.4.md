# Emulsion 1.4 · 私测及发布准备

## 供预览的介绍文案

**一张照片，五种胶片。**

把照片放进 Emulsion，拖动四角裁掉画面里多余的部分，沿网格把地平线调平。打开对比页，原图和五款胶片排在同一屏。点一下 Gold 200，再把分割线从亮部拖到阴影，看看颜色怎样变化。

这个版本加入了柯达金 200 的社区模拟、裁切旋转和镜头校正。每次构图都能撤销，调色保留在本机项目里。可以从「文件」导入索尼 α7C II 的 ARW，在支持的文件上使用 iPadOS 镜头校正。选好效果后导出 JPEG 或 PNG。

## 私测说明

- 设备需要 iPadOS 17 或更新版本。项目在 App 私有目录，升级前先保留相册或文件中的原件及导出图。删除 App 可能移除本地项目。
- RAW 为实验功能。系统解码能力因文件和系统版本而异。手动畸变和暗角调整使用通用模型，自动校正依赖系统对该文件的支持。输出为 8 位 SDR sRGB。原始文件超过 5000 万像素时仅可保存预览。
- 胶片效果为独立模拟，未经厂商认证。彩色配置和印相表改编自 [Andrea Volpato 的 spektrafilm](https://github.com/andreavolpato/spektrafilm)，© 2026，采用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。HP5 Plus 使用独立拟合。详见 [许可与修改记录](Emulsion.swiftpm/FilmData/CHANGELOG.txt)。
- CI 生成的 IPA 未签名，安装前需要有效签名与设备授权。它不能直接分发给公众安装。当前没有公开下载或 App Store 上架承诺。

## Build 19 的发布准备

设置中的「隐私与本机文件」可以离线查看。设备包的 PrivacyInfo.xcprivacy 以 CA92.1 声明语言和配方偏好。需按最终应用的实际行为复核 [Apple 必要原因 API 清单](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) 与 [隐私答复](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)。本机说明不能取代公开隐私政策网址。

- 公开分发前准备隐私政策网址、App 内易访问的政策链接和有实际联系方式的[支持页面](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)。请由作者确认联系人和托管地址。
- 按 [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) 与 [iPad 截图尺寸表](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/) 准备展示最终版本真实使用场景的截图。4:5 宣传图只适合社交媒体。
- [Apple Developer Program](https://developer.apple.com/help/account/basics/about-your-developer-account) 提供 App Store Connect 和测试分发权限。个人自签包仅供获授权的设备测试。

## 发布前由作者确认

- [ ] 在实体 iPad 上用自己的照片检查四角拖拽、分屏、连续缩放、长按和校正前后切换。重开项目确认构图及胶片一致。
- [ ] 用自己常用的 α7C II ARW 压缩模式，检查白平衡、高光、边缘、导出耗时和峰值内存。无损压缩 L/M/S 需分开核实。
- [ ] 确认文件共享、保存、取消和重新导入尺寸。先用已备份项目验证覆盖安装。
- [ ] 确认作者提供的正式图标、品牌名、隐私说明、支持入口和所有图像的发布权。请勿把私有测试照片或模拟器的系统图库截图公开使用。
- [ ] 对外分发前检查名称及第三方许可、签名、分发渠道和开发者账号条件。未获明确授权时不提交 TestFlight 或 App Store，不修改仓库可见性。

本页为发布准备草稿。用户选择功能优先级，Codex 辅助编程、测试和撰写说明。

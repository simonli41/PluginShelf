# PluginShelf 0.5 使用与设计说明

编写日期为 2026-12-01。适用对象是管理音频插件、反复试装软件并希望撤销文件移动的 Mac 用户。

## 主窗口

| 入口 | 用途 |
| --- | --- |
| 插件库 | 扫描 AU、VST2、VST3、AAX、CLAP 和 RTAS，搜索、筛选、收藏、查看系列或编辑分类。选中行后可查看详情、预览停用、整理目录或通过 Finder 定位。 |
| 安装收据 | 查看系统收据、关联文件和归属。保留原有预览、保护、忽略和确认流程。 |
| 安装包 | 在「待整理」「已归档」「整理记录」之间切换。首次进入才读取下载目录。 |
| 恢复区 | 按批查看插件停用与目录整理记录，恢复原路径或确认移至废纸篓。 |
| 清单对比 | 记录当前插件清单，查看新增、移除、变化，导出 JSON。 |

「插件库」仍是启动页面。窗口使用标准标题栏、统一工具栏、可折叠侧栏和真实表格。红、黄、绿按钮由系统提供，保留悬停符号、缩小、全屏和平铺菜单。默认跟随系统外观，也可在工具栏切换浅色和深色。

## 在主应用中整理安装包

1. 进入「安装包」的「待整理」。默认勾选高可信的 DMG、PKG、MPKG、APP、安装文件夹，以及清单中确有安装项的 ZIP、RAR、7z。
2. 选择行可看识别依据。未确定的压缩包、XIP、ISO 等在「待确认」中手动勾选。「留在下载」会跨重启记住选择。搜索、类型、压缩格式和排序用于缩小当前列表。
3. 点「归档 N 项」或按 ⇧⌘A。只移动当前筛选范围内的勾选项到 `~/Downloads/安装包归档`。整夹和原压缩包一起保留。遇到同名目标会添加编号。
4. 在完成提示点「撤销本次」，或从「已归档」恢复单项、从「整理记录」恢复一批。同名恢复冲突会保留两份文件，处理冲突后可再试。
5. 系统如询问访问「下载」的权限，请依据要执行的操作选择。拒绝后页面提供错误信息和重新扫描入口。插件页的日常扫描独立于此权限。

归档继续使用 InstallerShelf 的 `~/Library/Application Support/InstallerShelf/State.json` 与 `State.lock`，已有保留项和撤销记录可直接读取。插件的原有偏好、基准与恢复区继续使用 PluginShelf 的路径。⌘F、⌘R 在安装包区域执行搜索和刷新，在其他页面沿用插件操作。

![macOS 27 的安装包页。合成样本展示四种安装格式、右侧的识别依据与底部的归档操作。](installers.jpg)

## 视觉与交互

窗口采用 macOS 原生导航和工具栏。搜索、选择器、常用操作使用系统 Liquid Glass，玻璃后的冷色光带呼应音频波形。列表保留独立阅读面，图标、选中状态和焦点可通过键盘识别。动画由用户动作触发，包括切换格式、展开详情、按下按钮和切换页面。开启「减少动态效果」后省去移动与弹性，开启「降低透明度」后使用实底，增强对比度时加重边界。

交付目标为最新正式版 Xcode 27.2 随附的 macOS 27.2 SDK，最低运行系统为 macOS 15。macOS 26 和 27 可使用原生玻璃。macOS 15 使用系统材质和高光。每份二进制的实际链接 SDK 和运行验证以维护记录为准。 [Apple Xcode 系统要求](https://developer.apple.com/xcode/system-requirements/) · [Apple Liquid Glass 指南](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views)

## 开源设计研读

已下载以下 MIT 项目的源码快照，比较实现后按 PluginShelf 的界面与文件操作流程独立实现。构建无需下载这些项目。

| 源文件 | 实际观察 | 应用到本项目 |
| --- | --- | --- |
| [swiftui-macos-app · HeroCard](https://github.com/SohrabZ/swiftui-macos-app/blob/fb677fb68686f429aeb6882beb96caeeb8b39c29/Sources/LiquidGlassDemo/HeroCard.swift) | 底层着色与上层折射分开。玻璃附在已经确定尺寸的视图上。 | 背景与交互面的材质独立；在按钮布局之后施加玻璃。 |
| [StableBar · BarBorder](https://github.com/Seb-GRAF/StableBar/blob/34ffe15fb16122b0940d516b1296354ad05f4742/Sources/StableBar/Bar/BarBorder.swift) | 玻璃表面单独读取系统透明度偏好，动态效果也有独立开关。 | 集中处理材质降级、实底和动画，避免每个页面自行猜测。 |
| [apple-agent-kit · LiquidGlassShowcase](https://github.com/schovi/apple-agent-kit/blob/2b590a1e6417e58244bd32de32e5dc13aacd2cf4/examples/macos-native-swift/Sources/LiquidGlassShowcase/Patterns.swift) | 浮动操作和滚动内容分层，相邻控件由 GlassEffectContainer 协同绘制。 | 格式选择共用玻璃容器；密集表格只在外围设置阅读面。 |

Apple 在 WWDC26 演示了 macOS 27 的侧栏边缘、选中项字重、滚动边缘和工具栏玻璃。主窗口采用系统组件，外观随运行系统更新。 [Modernize your AppKit app](https://developer.apple.com/videos/play/wwdc2026/289/)

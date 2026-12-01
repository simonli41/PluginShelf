# 开发与维护记录

## 2026-12-01 · 调研与基线

- 起点为 PluginShelf 的 98775b1，工作区另有完整的本地 InstallerShelf Swift 包。已核对两边的包清单、启动入口、历史还原、下载扫描与签名脚本。
- 阅读 Apple 的 Xcode 兼容矩阵、macOS 27 的 AppKit 更新、SwiftUI 玻璃与辅助功能说明。比对了三个 MIT 项目的具体源码，固定版本与采用理由见[设计说明](specification.md)。
- 先建立[实施计划](plan.md)。新的交互入口复用原归档协议，以便两个应用认得同一批文件。

## 共享安装包工作流

- 将独立应用原有的选择、筛选和异步状态模型移入本地包的 InstallerShelfWorkflow。两个应用各有自己的界面，共用一个工作流实现。
- 根包通过本地路径引用 InstallerShelfCore 和 InstallerShelfWorkflow。下载位置、保留身份、跨进程文件锁、同名避让和批次日志均由既有 ShelfStore 管理。测试可注入临时下载目录。

## 窗口、材质和交互

- 主入口继续用 SwiftUI Window、NavigationSplitView 和统一工具栏。已移除旧版替换 NSTableView 选中背景的 AppKit 图层，恢复系统对焦点、失焦和键盘多选的处理。
- 新增 ShelfGlass，集中实现系统玻璃、旧系统材质和辅助功能实底。选择器在同一玻璃容器中移动高亮，详情和按钮使用短时弹性过渡。页面波形只随导航改变，无常驻计时器。
- 安装包入口支持三种页面、筛选、识别依据、保留、Finder 定位、按当前勾选归档和恢复。插件与安装包的搜索、刷新按所在页面分派。下载权限说明随主应用打包。
- 已用合成清单检查浅色、深色和 890 点窄窗，调整了深色侧栏图标的可见度。Dock 图标由打包脚本按尺寸绘制，与窗口内的波形标志使用同一配色。

## 打包与初步回归

- 使用 Apple 软件更新目录中的签名 CLT 27.2 编译器与 SDK 在临时目录验证新工具链，未替换本机 CLT。SDK 的 SwiftUI 模块版本为 8.1；SwiftUI 在 Xcode 27 将 State 改成了宏。正式 CI 使用完整 Xcode。 [Apple 的 State 技术说明](https://developer.apple.com/documentation/technotes/tn3211-resolving-swiftui-source-incompatibilities-for-state-and-contentbuilder)
- 此版本的发布工作流显式选择 Xcode 27.2。打包脚本读取实际 SDK，为 arm64 和 x86_64 分别编译并核对每个切片的 LC_BUILD_VERSION。最低部署版本仍为 15.0。ZIP 使用即席签名。
- 通过 24 项 PluginShelf 测试和 14 项 InstallerShelf 测试。新的集成用例用独立版存储生成旧批次，再由主应用的模型读取、按可见集合归档、恢复单项与整批，最后用原存储复核磁盘与历史。
- 本机 macOS 15.5 的兼容包已通过窗口启动检查。该检查从实际主窗口读取工具栏和标准关闭、最小化、缩放按钮。

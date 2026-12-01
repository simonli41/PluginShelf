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

- 使用 Apple 软件更新目录中的签名 CLT 27.2 编译器与 SDK 在临时目录验证新工具链，未替换本机 CLT。SDK 的 SwiftUI 模块版本为 8.1。SwiftUI 在 Xcode 27 将 State 改成了宏。独立 CLT 27.2 中缺少 SwiftUIMacros，测试编译定位到这个依赖后，在完整 Xcode 上完成新版工作流测试。 [Apple 的 State 技术说明](https://developer.apple.com/documentation/technotes/tn3211-resolving-swiftui-source-incompatibilities-for-state-and-contentbuilder)
- 此版本的发布工作流显式选择 Xcode 27.2。打包脚本读取实际 SDK，为 arm64 和 x86_64 分别编译并核对每个切片的 LC_BUILD_VERSION。最低部署版本仍为 15.0。ZIP 使用即席签名。
- 通过 24 项 PluginShelf 测试和 14 项 InstallerShelf 测试。新的集成用例用独立版存储生成旧批次，再由主应用的模型读取、按可见集合归档、恢复单项与整批，最后用原存储复核磁盘与历史。
- 本机 macOS 15.5 的兼容包已通过窗口启动检查。该检查从实际主窗口读取工具栏和标准关闭、最小化、缩放按钮。

## 修改时从哪里入手

| 修改内容 | 入口 | 回归点 |
| --- | --- | --- |
| 窗口、红绿灯、导航或菜单快捷键 | `Sources/PluginShelf/PluginShelfApp.swift` | 对打包后的可执行文件运行 `--check-window`；在插件页及安装包页分别尝试搜索、刷新。 |
| 玻璃、控件和页面切换 | `ShelfGlass.swift`、`ShelfDesign.swift` | 在深浅两种外观检查列表文字、键盘焦点、格式选中和危险操作。在系统辅助功能中切换降低透明度、减少动态效果和增强对比度。 |
| 下载页面与按钮 | `Sources/PluginShelf/InstallerWorkspace.swift` | 核对当前页、当前筛选范围和勾选数；在窄窗口操作详情及恢复。 |
| 勾选、搜索和异步工作流 | `InstallerShelf/Sources/InstallerShelfWorkflow/ShelfModel.swift` | 两个 App 均使用此模型。检查页面切换、重新扫描和旧批次撤销。 |
| 识别格式与归档可靠性 | `InstallerShelf/Sources/InstallerShelfCore/` | 查看 InstallerScanner、压缩包清单读取器、ShelfStore 和 DiskDirectory；运行独立包的冲突、并发与中断恢复测试。 |
| 插件保护、移动和恢复 | `Sources/RackCore/` | 运行 RackCoreTests 与主应用的预览、暂存、恢复工作流。 |
| 发布工具链 | `.github/workflows/macos.yml`、`scripts/build-app.sh` | 同步更新 Xcode 路径、REQUIRED_SDK_VERSION 和制品名称；检查两个切片、最低系统版本和签名。 |

### 复现验收

在完整 Xcode 的开发目录下从项目根目录运行。预览测试使用临时创建的插件和安装包，输出包含浅色、深色、窄窗、安装收据、恢复区、清单对比、停用确认和安装包页面。

```sh
export DEVELOPER_DIR=/Applications/Xcode_27.2.app/Contents/Developer
mkdir -p dist/previews
PLUGIN_SHELF_PREVIEW_DIRECTORY="$PWD/dist/previews" swift test --disable-xctest --no-parallel
swift test --package-path InstallerShelf --disable-xctest
REQUIRED_SDK_VERSION=27.2 scripts/build-app.sh
verify_dir=$(mktemp -d)
ditto -x -k dist/PluginShelf-universal.zip "$verify_dir"
app="$verify_dir/PluginShelf.app"
xcrun vtool -show-build "$app/Contents/MacOS/PluginShelf"
codesign --verify --strict --all-architectures "$app"
"$app/Contents/MacOS/PluginShelf" --check-window
```

`--check-window` 从真实 App 的 Window 场景取出 NSWindow，检查工具栏以及 AppKit 提供的关闭、最小化和缩放按钮后退出。`--check` 用于核对只读扫描；它会输出实际插件统计。在维护截图和公开报告中使用合成样本。

## macOS 27 首轮构建与复核

- 获得授权后，将改动推到原仓库的新分支 `codex/liquid-glass-installer-shelf`。本地 Git 无命令行凭据，改用已连接的 GitHub 账号写入 Git 对象，并逐树核对远程内容与本地一致。
- 完整 Xcode 27.2（27B52）、Swift 6.4.2 在 macOS 27.0.1（26A434）通过 24 项主包和 14 项独立包测试，成功打包。首轮跨系统作业在 lipo 参数解析处停止。已经在本机复现，将输入文件置于 `-verify_arch` 前，再运行两台机器的检查。 [首轮构建](https://github.com/simonli41/PluginShelf/actions/runs/46582567916)
- 下载首轮 CI 的制品，核对 GitHub 外层摘要及脚本输出的内层 ZIP 摘要。解压后，两个切片实际标注 SDK 27.2 和最低版本 15.0。本机 macOS 15.5 原生及 Rosetta 运行均能完成只读扫描，并通过原生窗口控件检查。
- 首轮预览中，AppKit 离屏缓存缺少系统合成的材质和部分波形。预览测试改用 ScreenCaptureKit 的 currentProcess 按窗口编号抓取合成结果，限制在测试进程自身的合成样本窗口内，并按照运行器可用屏幕设置尺寸。

## 双系统复核与波形修订

- 第二轮的两个包共 38 项测试通过。macOS 15.8.2 在解压出的同一 App 上完成了签名、双架构、只读扫描和原生窗口控件检查。macOS 27.0.1 的 lipo 对同一命令仍报告输入文件数量错误，故改用打包环节已经验证的 `vtool -arch` 逐片读取构建记录。本机以缺失的 i386 切片作反例，确认该检查会以非零状态退出。 [第二轮构建](https://github.com/simonli41/PluginShelf/actions/runs/46583544466)
- 合成后的 27 系统截图中，标题文字和工具栏已完整，虚拟显示器的波形仍缺失。将 Canvas 换为可插值的 SwiftUI Shape，使用同一组坐标绘制曲面、细线与高光边缘。标题的静态艺术与窗口的透明度偏好独立，减少动态效果仍可关闭过渡。预览窗口采用统一工具栏和完整尺寸内容区。
- 本机发现 ScreenCaptureKit 为新创建的整幅内容窗口短暂报告 252 × 260 的预览尺寸。改从已布局的 NSWindow 和屏幕倍率计算导出尺寸，复核本机安装包样图为 2560 × 1480。样本加入 DMG、MPKG 和 APP，一次回归可以同时证明筛选外仍被勾选的文件留在原位。

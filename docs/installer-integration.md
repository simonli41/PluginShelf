# PluginShelf 0.4.7 的安装包整理

基线是发布标签 `v0.4.7`（`94df568`）。此次改动限定在安装包入口、关联命令、下载目录权限说明及工作流测试。原版插件页仍是启动页。

## 使用

侧栏按用途分组。「资源库」依次是插件库、安装收据、安装包，「维护」依次是恢复区、清单对比。

进入「资源库」下的「安装包」会首次扫描下载目录。「待整理」中可以搜索、按类型筛选、查看识别依据、勾选归档或选择「留在下载」。点「归档」会将当前筛选结果中勾选的文件移到 `~/Downloads/安装包归档`。自动识别的压缩包和需要人工确认的文件分别列在「可归档」与「待确认」。

在「已归档」中选择文件可恢复单项，或在「整理记录」中撤销整批。同名冲突会保留已有文件，并在记录中说明结果。只在安装包页面，⌘F 搜索安装包，⌘R 重扫下载目录，⇧⌘A 归档勾选项。

## 维护

1. 在 `Sources/PluginShelf/PluginShelfApp.swift` 接入原有侧栏、工具栏和菜单。新页面使用 0.4.7 的标题、配色、选中样式和按钮。
2. `Sources/PluginShelf/InstallerWorkspace.swift` 展示安装包。`InstallerShelfWorkflow` 负责选择和筛选，`InstallerShelfCore` 负责识别、文件移动、冲突处理和跨进程锁。两个 App 共用 `~/Library/Application Support/InstallerShelf/State.json`，可以接续独立版的整理记录。
3. 从项目根目录运行 `swift test --disable-xctest` 和 `swift test --package-path InstallerShelf --disable-xctest`。主应用集成用例用临时下载目录覆盖筛选后归档、既有批次、单项恢复与整批撤销。
4. 运行 `DIST_DIR=dist/PluginShelf-0.4.7-InstallerShelf scripts/build-app.sh` 生成 App 与通用 ZIP。用 `git diff --name-status v0.4.7` 核对改动范围。

## 本次验收

2026-12-01 在 macOS 15.5 上运行两个包，共通过 24 项主包测试和 14 项 InstallerShelf 测试。已从 ZIP 解压应用并校验签名，Apple Silicon 原生与 Rosetta 扫描输出均与原版 0.4.7 一致。通过 Launch Services 打开集成版后已确认主窗口可见。

应用版本为 0.4.7（13）。打包图标与原版文件的 SHA-256 相同。对比两边同一组合成插件的浅色和深色截图，主内容区的标题、搜索栏和格式按钮逐像素一致。侧栏按用户提供的示例分成两组，各行继续使用 0.4.7 原有的高亮与图标样式。

分组后的代码提交为 `421dcf1`。原版发布工作流的通用打包、macOS 15 验证和 macOS 27 验证均通过，后者也完成了使用 macOS 27 SDK 的 arm64 打包。本机交付的 ZIP 摘要可在同目录用 `shasum -a 256 -c SHA256SUMS.txt` 复核。 [GitHub Actions 验收记录](https://github.com/simonli41/PluginShelf/actions/runs/46612847448)

# PluginShelf 0.4.7 的安装包管理

从 PluginShelf 侧栏的「资源库 → 安装包」进入完整的 InstallerShelf 工作区。点工具栏「返回 PluginShelf」或按 ⌘[，可以回到进入前的插件页面。PluginShelf 的应用版本为 0.4.7（13）。

## 安装包怎么整理

| 页面 | 可用操作 |
| --- | --- |
| 待整理 | 在「可归档」「待确认」「已保留」之间切换，按名称搜索，按格式和压缩格式筛选、排序。可以留在下载、重新纳入，也可以只归档当前筛选结果中勾选的项目。 |
| 已归档 | 查看文件、原名称和归档日期。在 Finder 显示、复制路径，或将有整理记录的单个文件恢复到下载。 |
| 整理记录 | 查看批次、每个文件的状态和操作结果。可以恢复单项、撤销整个批次，也可以在处理同名冲突后重试。 |

工作区保留独立版的「打开下载」「打开归档」、详情开关及外观菜单。⌘F 搜索安装包，⌘R 重新扫描，⇧⌘A 归档当前勾选项。归档位置是 `~/Downloads/安装包归档`。两个应用读取同一份 `~/Library/Application Support/InstallerShelf/State.json`，已有批次和「留在下载」标记可以接续使用。

## 怎样判断是否包含音频插件

「待整理」和「已归档」会在可见文件的名称下标出「音频插件」或「疑似插件」。选中一项，右侧详情会列出判断结果、格式和包内路径。以中性名称 `Copper Tools.pkg` 为例，清单里有 `Copper Delay.component` 和 `Copper Delay.vst3` 时，详情会同时显示 AU 和 VST3。

| 详情结果 | 依据 |
| --- | --- |
| 包含音频插件 | 在安装目标或包内目录中发现 AU、AUv3、VST2、VST3、AAX、CLAP 或 RTAS 的插件结构。同一安装包可以命中多种格式。 |
| 疑似音频插件 | 外层或内层的文件名带有插件格式标记，内容尚不足以确认。 |
| 未发现音频插件 | 在已检查的内容里未找到插件结构。普通采样文件、音频编辑器和说明书可以得到这个结果。 |
| 待判断 | 内容暂时无法确认，例如映像尚未检查、压缩包受保护、安装包依赖脚本，或已超过读取上限。详情显示具体原因。 |

PKG、MPKG、ZIP、RAR、7z、应用和候选文件夹会自动检查。DMG 或 ISO 可在详情中点「检查映像内容」。如果压缩包或文件夹里有映像，点「检查内部映像」。检查只读挂载到本次创建的临时位置，结束后卸载。归档的勾选、保留和恢复由独立版既有规则决定。

## 实施计划和维护记录

1. **核对基线。** PluginShelf 从发布版 `v0.4.7`（`94df568`）接入。对照本机独立版 InstallerShelf `v0.1.3`（`c4aedae`）后，确认先前的简化页面重复实现了部分界面，仓库内已有完整原版源码。接入计划依次是复用原版界面、增加内容识别、用临时样本验证、打包和兼容性检查。
2. **共用原版界面。** `InstallerShelf/Package.swift` 导出 `InstallerShelfUI`。独立版入口和 PluginShelf 的「安装包」都使用 `InstallerShelfWorkspace` 及同一组菜单命令。主应用仅在 `PluginShelfApp.swift` 和 `Model.swift` 接入路由及返回位置。后续界面改动集中在 `InstallerShelf/Sources/InstallerShelf/`。MIT 许可随 App 打包。
3. **读取安装内容。** `AudioPluginInspector.swift` 处理 PKG 组件的 `PackageInfo`、BOM 清单和安装位置，必要时通过系统 `pkgutil` 读取载荷。多组件分发包逐个关联 BOM 与安装目标。ZIP 复用原中央目录读取器，RAR、7z 复用系统 libarchive。磁盘映像由 `hdiutil` 只读挂载。整个过程中只读元数据或文件，安装程序和脚本无需运行。
4. **解释识别结果。** `AudioPluginInspection.swift` 记录每种命中格式的依据。通用的 `.component` 需要标准 AU 安装位置或音频组件元数据。AUv3 使用扩展描述文件声明的 Audio Unit 扩展点。卷内路径可见但音频用途不明时会提示待判断。依赖联网或脚本安装的内容、受保护的清单以及超过上限的内嵌文件可能需要人工判断。
5. **限制读取与更新状态。** `InspectionCommand.swift` 限制系统工具的时间和输出。自动检查每项最多 10 秒，主动检查映像最多 35 秒，再单独执行卸载。内嵌安装文件以流式临时副本检查，自动流程共用 192 MiB 配额，主动检查共用 512 MiB。一次最多检查两个映像。`ShelfModel` 按位置缓存本轮结果，刷新或移动后重新读取，并对照文件身份防止同名替换沿用旧结论。
6. **验证两个入口。** 主包的 `WorkflowTests.swift` 覆盖真实 PKG、进入前的页面、既有独立版记录、筛选归档和恢复。独立包的 `AudioPluginTests.swift` 使用 `pkgbuild`、`productbuild` 和 `hdiutil` 生成样本，覆盖多格式、多组件、嵌套 PKG 和 DMG、普通软件、音频采样、同名替换和挂载清理。样本全部位于临时目录。

## 复现与交付

以下命令在项目根目录运行。

```sh
swift test --disable-xctest
swift test --package-path InstallerShelf --disable-xctest
swift build --package-path InstallerShelf --product InstallerShelf
DIST_DIR=dist/PluginShelf-0.4.7-FullInstallerShelf scripts/build-app.sh
```

主包还有两个按需验收项。在本机显式设置 `PLUGIN_SHELF_LIVE_READ=1` 和 `PLUGIN_SHELF_TEST_TRASH=1` 可验证真实收据的只读查询，以及临时测试插件的系统废纸篓操作。`PLUGIN_SHELF_PREVIEW_DIRECTORY` 指向已有目录时，主包工作流测试也会输出合成样本的界面截图。

完整工作区的本机验收使用 macOS 15.5。原插件库的浅色、深色和紧凑布局，以及安装收据页，与上一个 0.4.7 集成包的同组合成截图逐像素一致。通用 ZIP 可解压校验签名，分发目录的 `SHA256SUMS.txt` 可用 `shasum -a 256 -c SHA256SUMS.txt` 复核。

2026-12-01 在本机对完整版本运行 24 项 PluginShelf 测试和 19 项 InstallerShelf 测试，全部通过。独立版入口可单独编译。从 ZIP 解压后已校验双架构签名，并用 Apple Silicon 原生与 Rosetta 分别运行 `--check`，两次输出均与原版 0.4.7 一致。应用图标与原版逐字节相同，Launch Services 打开交付包后已确认主窗口可见。

提交 `bb43016` 的通用打包、macOS 15.8.2 和 macOS 27.0.1 三个 CI 作业均通过。两台验证机都运行了主包及 InstallerShelf 的测试，包括实际挂载并卸载临时 DMG，并验证同一通用包。macOS 27 作业另用 27.0 SDK 构建了 arm64 应用并核对可执行文件的 SDK 标记。 [本次 GitHub Actions 记录与构建产物](https://github.com/simonli41/PluginShelf/actions/runs/46620304344)

此前的简化版本在 `421dcf1` 完成侧栏分组。「资源库」包括插件库、安装收据、安装包，「维护」包括恢复区、清单对比。该阶段的 macOS 15、macOS 27 和通用打包记录可供回溯。 [前一版 CI 记录](https://github.com/simonli41/PluginShelf/actions/runs/46612847448)

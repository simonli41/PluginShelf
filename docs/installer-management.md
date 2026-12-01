# PluginShelf 0.4.7 安装包管理

## 使用说明

在 PluginShelf 的「资源库 → 安装包」里整理下载文件夹。左栏持续显示插件库、安装收据、安装包、恢复区和清单对比。「待整理」「已归档」「整理记录」在安装包页内切换。

| 页面 | 操作 |
| --- | --- |
| 待整理 | 按名称搜索、按格式和范围筛选、排序、查看识别依据，勾选当前结果后归档。可以把项目留在下载，随后重新纳入。 |
| 已归档 | 按归档名或原名搜索，查看原名称与归档时间，在 Finder 中显示、复制路径、按项恢复。 |
| 整理记录 | 查看批次、原名、重名时使用的归档名和逐项恢复状态，撤销本批或查看操作问题。 |

安装包页面的 ⌘F 聚焦搜索，⌘R 扫描下载，⇧⌘A 归档当前显示且已勾选的项目。归档和恢复使用本地独立版相同的目录和整理记录。文件夹整夹移动，恢复遇到同名文件会留下可重试的记录。

## 基线与实施计划

1. 校验本地封存档案 `PluginShelf-v0.4.7-2026-12-01-sealed.zip` 及内部校验表，将封存源码压缩包直接解到新的工作副本。已逐一核对 19 个封存条目，33 个源码文件与发布提交 `94df568ffa013de72343b7bd4927c7ac5460fb5a` 一致。封存 ZIP 的 SHA-256 是 `5d60bc69914506921cb676f87d06b410175773af50ee7cb2c4433940c810393d`。
2. 对照同机 InstallerShelf 源码 `669ddff`、README、协作说明和测试。复用其扫描、压缩包读取、文件移动、并发锁、日志和状态模型，将操作接进 PluginShelf 的原生详情区。
3. 采用 0.4.7 的标题、筛选控件、表格选中样式、字体、配色和外观设置。按参考图分为「资源库」和「维护」，在安装包页内提供三个子页及完整操作。
4. 用临时下载和状态目录验证识别、待确认、保留、归档、批次、冲突及恢复。检查浅色、深色、最小窗口及切回插件库的操作，核对原有页面源码与截图。
5. 构建通用 App 和分发包，核对版本、图标、架构、签名和启动，并在此记录交付结果。

## 实施记录 · 2026 年 12 月 1 日

| 步骤 | 改动与核验 |
| --- | --- |
| 还原工作副本 | 直接解开封存中的 `PluginShelf-v0.4.7-source.tar.gz`，其 SHA-256 为 `b7066e54c9537f238539212e7e1fc2cd3659f9061c5dea7487a01bbf4d8a1d0f`。在独立分支 `codex/0.4.7-installer-management` 上开发。 |
| 导入本地功能 | 从同机 InstallerShelf 提交 `669ddff5f76eef68476e106576416130bf2b0d30` 复制 `Sources/CArchive`、`Sources/InstallerShelfCore` 和 `Sources/InstallerShelfWorkflow`。用逐目录比较核对了三个模块的完整源码。MIT 许可同时随 App 分发。 |
| 接到主窗口 | `Sources/PluginShelf/PluginShelfApp.swift` 负责侧栏分组、页面与快捷键路由，`Model.swift` 增加安装包入口。进入安装包页时才首次读取下载目录。页面共用 0.4.7 的字体、控件、主题和窗口。 |
| 接入文件与历史操作 | `Sources/PluginShelf/InstallerManagement` 下的 `InstallerFilesView.swift` 管理列表、筛选和详情，`InstallerHistoryView.swift` 管理批次与恢复，`InstallerFeedback.swift` 呈现操作结果和逐项问题，`InstallerManagementView.swift` 负责页内切换、文件夹入口和读取失败后的重试。 |
| 核对旧数据 | 使用独立版的归档目录和 `~/Library/Application Support/InstallerShelf/State.json`。原有的保留标记、归档名称、文件身份和批次记录可直接读取。两个进程的文件移动沿用同一把 `State.lock` 文件锁。 |
| 核对原页面 | 以同机同测试数据重新渲染封存源码与集成版。插件库的浅色、深色、最小窗口和安装收据的内容区在对照区域逐像素一致，停用预览整张一致。恢复区和清单对比在该区域内的差异仅位于批次和基准清单的时间文字。 |
| 验证和打包 | 在 macOS 15.5 运行了下列完整验证，并启动了分发版 App 的实际主窗口。打开 ZIP、展开 PKG 后，包内 App 的逐文件内容与工作副本构建出的 App 一致。两种架构均通过签名校验，图标、权限、系统要求、标识和版本已与封存包核对。 |

## 功能核对

| 场景 | 在应用中的操作和结果 |
| --- | --- |
| 待整理 | DMG、PKG、MPKG、APP 及直接含安装项的文件夹进入可归档列表。ZIP、RAR、7z 按内部清单识别。普通压缩包、XIP、ISO、RAR 分卷和仅深层命中的文件夹可在「待确认」里检查并手动勾选。 |
| 选择范围 | 可按名称搜索，按类型或单一压缩格式筛选，按名称、最近修改或大小排序。只有当前显示且已勾选的项会归档。详情说明识别依据。「留在下载」跨重启保存，「重新纳入」可让项目回到相应列表。 |
| 归档 | 首次操作创建 `~/Downloads/安装包归档`。文件夹连同配套文件、压缩包连同原始内容一起移动。归档位置遇到重名会生成带序号的归档名。可在详情中复制路径或在 Finder 中显示。 |
| 恢复 | 已归档页支持按原名或归档名查找，按项恢复。整理记录支持按批撤销。遇到恢复位置冲突时，详情指出失败项目，成功项照常恢复，解决重名后可重试剩余项。 |
| 状态与异常 | 下载中的临时项目会跳过。不可读的日志、不可用的归档目录和下载权限错误会在页面说明。独立版的文件身份检查、并发锁和中断后的日志恢复均已接入。 |

## 复现验证

在工作副本根目录执行。完整测试需要登录图形会话，真实窗口点击仅发送给临时测试窗口。归档、冲突、恢复和废纸篓测试均使用临时样本。实时插件和收据检查只读取现有目录。

```sh
mkdir -p dist/previews
PLUGIN_SHELF_LIVE_READ=1 PLUGIN_SHELF_TEST_TRASH=1 PLUGIN_SHELF_NATIVE_UI=1 \
  PLUGIN_SHELF_PREVIEW_DIRECTORY="$PWD/dist/previews" swift test --disable-xctest --no-parallel
scripts/build-app.sh
scripts/build-installer-pkg.py
(cd dist && shasum -a 256 PluginShelf-universal.zip PluginShelf-0.4.7-universal.pkg)
```

本机 38 项测试全部通过，包括 23 项封存版回归、13 项 InstallerShelf 行为测试和 2 项集成测试。`InstallerManagementTests.swift` 覆盖已有批次、跨重启保留、筛选、同名归档、部分恢复和冲突重试，同时生成六张安装包页截图。`InstallerNavigationTests.swift` 在实际窗口选择侧栏、点击归档和撤销，检查磁盘内容，再从同一侧栏返回插件库。

本次通用包保持 0.4.7（构建号 13），支持 macOS 15 起的 Apple 芯片和 Intel Mac。App 使用本地 ad hoc 签名。PKG 使用系统自带的 pkgbuild 与 productbuild 构建，目标为 `/Applications/PluginShelf.app`。重新构建时，签名与包的时间信息可能改变校验值。

| 本机分发文件 | SHA-256 |
| --- | --- |
| `dist/PluginShelf-universal.zip` | `363e54d741fb56592ebef4bda15a4de913f0a486abab56d219c26a988636d199` |
| `dist/PluginShelf-0.4.7-universal.pkg` | `c5de3af69b3672024f22009046076c7c5a32df1c56fcf55238b256ccd22f4ce0` |

## 交付验收

实现提交为 `7ec41768f48d7136b5ed9a4a625e4bd782e7c646`，父提交为封存的 0.4.7。各验证环境的结果如下。[该提交的 GitHub Actions 运行记录](https://github.com/simonli41/PluginShelf/actions/runs/46638993866)

| 环境 | 实际运行结果 |
| --- | --- |
| 本机 macOS 15.5 | 打开分发 App 后观察到该进程的主窗口。分别以 arm64 与 x86_64 运行从 ZIP 解出的二进制，两次 `--check` 输出与封存 App 完全一致。对照时均识别 317 个插件、0 条扫描警告。实时收据测试读到 55 张音频安装收据。 |
| GitHub macOS 15.8.2 | 使用 Swift 6.1.2 与 SDK 15.5。测试、Release 编译、通用包签名和从通用包启动自检均成功。 |
| GitHub macOS 27.0.1 | 使用 Swift 6.4 与 SDK 27.0。相同的通用包启动自检成功，另外独立构建并运行了 SDK 27 的 arm64 App。`vtool` 确认其最低系统为 15.0、链接 SDK 为 27.0。 |

GitHub 三项作业全部通过。真实桌面点击、真实用户插件和收据读取、Finder 废纸篓三个可选用例已在本机启用并运行。SDK 27 产物内的 `PluginShelf-arm64.zip` SHA-256 为 `c53e2248f08c3681957124290da72abe77557fe8fc4aea30bd6c3b759408fa60`。[SDK 27 构建产物](https://github.com/simonli41/PluginShelf/actions/runs/46638993866/artifacts/15484596038)

本次本地交付包括可直接打开的 App、通用 ZIP 和 PKG。PKG 的 `pkgutil --check-signature` 结果为无签名。此前单独保留的音频插件判定源码、样本和集成说明位于本机维护资源包 `InstallerShelf-AudioRecognition-bb43016.zip`，SHA-256 为 `22c14a5cec656dd1dd7d57778cb32655078c12234b32561ee13e773621920a23`。

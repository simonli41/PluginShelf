# InstallerShelf

InstallerShelf 是一款 macOS 下载文件夹整理工具。它先列出候选安装包，再把当前勾选的项目移到 `~/Downloads/安装包归档`。首次归档时会创建归档文件夹。

1. 打开 InstallerShelf，查看「待整理」列表。选中一行可在右侧查看识别依据，在行首可调整勾选。
2. 点「归档 N 项」或按 **⇧⌘A**。左下角「打开归档」可直接在 Finder 查看。
3. 要恢复时点「撤销本次」，或在「整理记录」中选择一批。在「已归档」的详情里也可恢复单个有记录的项目。

## 识别和归档

- DMG、PKG、MPKG、APP 和直接包含这些安装项的文件夹会出现在「可归档」。普通文件夹最多检查三层，识别到后整夹移动，保留原有目录结构、说明和配套文件。
- 选中「压缩包」可一起查看 ZIP、RAR、7z 和 XIP，也可以用「全部压缩格式」菜单只看一种。在「待整理」中切换可归档、待确认和已保留时，压缩包筛选会继续生效。
- ZIP、RAR 和 7z 通过包内清单识别。清单里找到 DMG、PKG、MPKG 或 macOS APP 就会默认勾选，压缩包内的多层目录也可识别。归档和恢复都移动原压缩包。 [PKWARE ZIP 格式规范](https://pkware.cachefly.net/webdocs/casestudies/APPNOTE.TXT) · [libarchive 支持的格式](https://github.com/libarchive/libarchive/wiki/LibarchiveFormats)
- 普通压缩包、清单无法读取的压缩包、RAR 分卷、XIP、ISO 和仅在深层找到安装项的普通文件夹会出现在「待确认」。在详情中选择「留在下载」可跨重启保留指定项。
- 扫描会跳过已识别的临时下载、空安装包、隐藏项目和符号链接。同名归档会依次附加 `(2)`、`(3)`。原路径有同名项目时，恢复会保留归档中的那份并提示冲突，可在处理后重试。
- 「整理记录」和保留状态保存在当前用户的 `~/Library/Application Support/InstallerShelf`。搜索、格式筛选和排序只影响当前显示的列表，归档动作以当前显示的勾选项为准。

## 设计依据

Mac 用户的下载整理讨论提到了分目录保存和避开浏览器尚未写完的文件。Attic 讨论中的用户希望预览能解释命中依据，并能把需要继续使用的项目留在原处。它们对应 InstallerShelf 的临时下载跳过、详情中的识别依据、保留选项和归档记录。 [r/MacOS 下载整理讨论](https://www.reddit.com/r/MacOS/comments/1utlhak/what_do_you_do_when_your_downloads_folder_becomes/) · [r/macapps Attic 讨论](https://www.reddit.com/r/macapps/comments/1x6pywz/attic_10_a_menu_bar_app_that_puts_old_screenshots/)

界面沿用 PluginShelf 的侧栏、停靠详情、连接式筛选、字号和描边，使用参考色卡的梅紫 `#946397` 和长春花蓝 `#B0BDEB`。浅色和深色按文字对比调整明度，外观默认跟随系统。字体使用本机可用的 Smartisan T 黑或苹方。

## 构建

最低系统版本为 macOS 15。用 Xcode Command Line Tools 运行以下命令，可在 `InstallerShelf/dist` 取得即席签名的通用 App 和 ZIP。

```sh
swift test --package-path InstallerShelf --disable-xctest
InstallerShelf/scripts/build-app.sh
```

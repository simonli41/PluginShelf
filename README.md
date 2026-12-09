# PluginShelf

在 Mac 上查找音频插件、核对安装包里的文件，把暂时用不到的插件移入恢复区。插件清单、安装包归档和操作记录都保存在本机。

**[下载最新版本](https://github.com/simonli41/PluginShelf/releases/latest)** · [English](README.en.md)

适用于 **macOS 15.0 及更新版本**，通用版支持 **Apple 芯片和 Intel Mac**。应用界面为简体中文。

![PluginShelf 深色界面中的插件库，显示格式筛选、原生列表和右侧详情](docs/media/plugin-library.png)

## 下载与安装

下载 ZIP，在 Finder 解压，将 `PluginShelf.app` 拖到「应用程序」并打开。首次启动会只读扫描当前用户和全机的标准插件目录。 [PluginShelf-1.0.0-universal.zip](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/PluginShelf-1.0.0-universal.zip)

需要安装器时可下载通用 PKG。两个下载文件的 SHA-256 都列在校验表中。 [PluginShelf-1.0.0-universal.pkg](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/PluginShelf-1.0.0-universal.pkg) · [SHA256SUMS.txt](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/SHA256SUMS.txt)

1.0.0 的 App 采用 ad hoc 签名，PKG 无发行签名，发布包尚未经过 Apple 公证。若首次打开时 macOS 无法验证开发者，请核对下载来源及 SHA-256，再查看 Apple 针对单个 App 的打开说明。 [Apple 支持](https://support.apple.com/zh-cn/102445)

## 功能

| 页面 | 可做什么 |
| --- | --- |
| **插件库** | 搜索、筛选和排序 AUv2、VST2、VST3、AAX、CLAP、RTAS，查看版本、厂商和路径。可安装本地独立插件包，批量预览和停用已选文件。 |
| **安装收据** | 按 macOS Installer 收据检查插件、独立程序和关联文件。勾选目标后预览暂存或卸载。 |
| **安装包** | 在下载或自选目录识别含音频插件的安装包，查看判断依据。可勾选归档，并按项恢复或撤销整批。 |
| **恢复区** | 查看操作批次、原路径和处理状态，把可恢复的插件放回原位。 |
| **清单对比** | 试装前记录基准，刷新后查看新增、移除和变更的插件，也可导出 JSON 清单。 |

排查宿主扫描时，可先退出宿主，再在插件库选择「对宿主隐藏全部插件…」。恢复后让宿主重新扫描。 [扫描范围与恢复步骤](docs/0.5.0.md#构建-20-的需求与计划)

<details>
<summary>查看安装包识别</summary>

![安装包识别结果，列出已确认的插件安装包、支持格式和判断依据](docs/media/installer-recognition.png)

</details>

## 构建与维护

使用包含 macOS 15 或更新 SDK 且支持 Swift Testing 的 Xcode 或 Command Line Tools。在仓库根目录运行以下命令。打包脚本会在 `dist/` 生成 App 与通用 ZIP。

```sh
swift test --disable-xctest
./scripts/build-app.sh
```

[更新日志](CHANGELOG.md) · [1.0.0 发布与验收](docs/1.0.0-release.md) · [贡献指南](CONTRIBUTING.md) · [报告问题](https://github.com/simonli41/PluginShelf/issues)

历史文档保留了扫描范围、收据归属核对、权限流程、界面规格和本机测试方法。 [0.5.0 使用说明与维护记录](docs/0.5.0.md) · [安装包管理集成记录](docs/installer-management.md) · [历史技术手册](https://github.com/simonli41/PluginShelf/blob/209b19597306efd97280c5adbb8f96eb46f02712/README.md) · [历史版本](https://github.com/simonli41/PluginShelf/releases)

安装包管理集成源自 InstallerShelf，相关组件随 App 分发时保留原 MIT 许可和版权声明。 [InstallerShelf 项目](https://github.com/simonli41/InstallerShelf) · [InstallerShelf 许可证](Resources/InstallerShelf-LICENSE.txt)

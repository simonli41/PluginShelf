# 开发和反馈

报告问题时附上 PluginShelf 版本、构建号、macOS 版本、芯片类型和可重复的操作步骤。安装包识别问题还可以提供文件扩展名、期望的插件格式，以及你有权分享的最小样本。发布截图和日志前请遮住账号信息、许可凭据和私人路径。

## 在本机验证修改

克隆仓库，在 macOS 15 或更新版本使用系统 Xcode 工具链。从仓库根目录执行以下命令。

```sh
swift test --disable-xctest
swift build -c release
```

界面修改需要在登录桌面下跑原生窗口用例。兼容性工作流也验证通用 ZIP 内的 App。

```sh
PLUGIN_SHELF_NATIVE_UI=1 swift test -c release --disable-xctest --no-parallel
```

提交变更时说明复现方式、行为变化和已执行的验证。打包、版本字段和维护记录的位置见正式版文档。[1.0.0 维护手册](docs/1.0.0-release.md)

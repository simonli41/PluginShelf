# PluginShelf

A native Mac app for managing audio plug-ins and their installers. Find what’s installed, see which files an installer added, and move plug-ins you want to set aside into Recovery. The catalog, archives, and operation history stay on your Mac.

**[Download the latest release](https://github.com/simonli41/PluginShelf/releases/latest)** · [简体中文](README.md)

Requires **macOS 15.0 or later**. The universal build supports **Apple silicon and Intel Macs**. The app interface is in Simplified Chinese.

![PluginShelf in dark mode, with format filters, a plug-in table, and a details panel](docs/media/plugin-library.png)

## Download and install

Download the ZIP, extract it in Finder, and drag `PluginShelf.app` into Applications. Opening the app for the first time runs a read-only scan of the standard user and system plug-in folders. [PluginShelf-1.0.0-universal.zip](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/PluginShelf-1.0.0-universal.zip)

A universal installer package is also available. The checksum manifest lists the SHA-256 hashes for both downloads. [PluginShelf-1.0.0-universal.pkg](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/PluginShelf-1.0.0-universal.pkg) · [SHA256SUMS.txt](https://github.com/simonli41/PluginShelf/releases/download/v1.0.0/SHA256SUMS.txt)

The 1.0.0 app is ad hoc signed. The PKG is unsigned and the release is unnotarized. If macOS reports that it cannot verify the developer, check the download source and SHA-256, then consult Apple’s instructions for opening an individual app. [Apple Support](https://support.apple.com/en-us/102445)

## What you can do

| Page | Tools |
| --- | --- |
| **Plug-in Library** (插件库) | Search, filter, and sort AUv2, VST2, VST3, AAX, CLAP, and RTAS. Inspect versions, vendors, and paths, install a local plug-in bundle, or preview and disable selected files. |
| **Installer Receipts** (安装收据) | Inspect plug-ins, standalone apps, and related files listed in macOS Installer receipts. Choose files and preview what will be staged or uninstalled. |
| **Installers** (安装包) | Identify packages containing audio plug-ins in Downloads or a folder you choose. Review the evidence, archive selected files, and restore items individually or undo a batch. |
| **Recovery** (恢复区) | Review operation batches, original paths, and file status. Restore eligible plug-ins to their original locations. |
| **Snapshot Comparison** (清单对比) | Record a baseline before trying an installer, refresh afterward, and see what plug-ins were added, removed, or changed. Export the inventory as JSON. |

To troubleshoot a DAW’s plug-in scan, quit the host and then use **对宿主隐藏全部插件…** in the library to temporarily hide plug-ins from it. Rescan from the host after restoring them. [Supported locations and restore steps in Chinese](docs/0.5.0.md#构建-20-的需求与计划)

<details>
<summary>See installer recognition</summary>

![Installer recognition results showing confirmed audio plug-in installers, formats, and the evidence used](docs/media/installer-recognition.png)

</details>

## Build and maintenance

Use Xcode or Command Line Tools with Swift Testing and a macOS 15 or newer SDK. Run these commands from the repository root. The build script puts the app and universal ZIP in `dist/`.

```sh
swift test --disable-xctest
./scripts/build-app.sh
```

[Changelog](CHANGELOG.md) · [1.0.0 release and verification](docs/1.0.0-release.md) · [Contributing](CONTRIBUTING.md) · [Report an issue](https://github.com/simonli41/PluginShelf/issues)

The archived technical guide documents scan locations, receipt ownership checks, permissions, interface specifications, and local test procedures. [0.5.0 user and maintenance guide in Chinese](docs/0.5.0.md) · [Installer integration in Chinese](docs/installer-management.md) · [Archived technical guide in Chinese](https://github.com/simonli41/PluginShelf/blob/209b19597306efd97280c5adbb8f96eb46f02712/README.md) · [Past releases](https://github.com/simonli41/PluginShelf/releases)

The installer management integration incorporates components from InstallerShelf. Those components retain their MIT license and original copyright notice in the distributed app. [InstallerShelf project](https://github.com/simonli41/InstallerShelf) · [InstallerShelf license](Resources/InstallerShelf-LICENSE.txt)

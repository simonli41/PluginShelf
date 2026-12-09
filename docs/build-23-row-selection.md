# 构建 23 的文件列表与侧栏修复

以 0.5.0 构建 22 为对照。用户的两张截图分别用于核对文字在高亮行中的位置和侧栏焦点边框。

1. 在原生窗口以合成文件复现问题。采样文字墨迹与整行底色，核对点击、程序设置选择、键盘切换后的状态。
2. 统一单行文字、双行标题与图标的垂直对齐。对安装包文件、归档、整理记录、收据和恢复区检查选中的行。勾选操作应保持原有语义。
3. 关闭侧栏的蓝色系统焦点效果，保留键盘可达性和带主题色的当前项。在深、浅、高对比度主题和窄窗口复验。
4. 比较大列表的选择、滚动和筛选基准，重复执行原生窗口与隔离文件系统的回归。验证通用 App、ZIP、PKG 和两个架构的只读扫描。

核验只使用临时插件、归档及偏好设置。发布前保留旧构建的安装包和校验值。[Apple 表格行的选择绘制](https://developer.apple.com/documentation/appkit/nstablerowview/drawselection%28in%3A%29) · [Apple 的焦点效果控制](https://developer.apple.com/documentation/swiftui/view/focuseffectdisabled%28_%3A%29) · [AppKit 的文字基线](https://developer.apple.com/documentation/appkit/nsview/firstbaselineoffsetfromtop)

## 实施

- 构建 22 在插件库给原生文字栏使用固定的 18 点高度。截图采样中，中文样本的文字中心偏上 1.75 点。构建 23 用标签的自然高度、字体基线和大写字高定位单行文字，双行名称和变体按组居中，图标仍以行中线为准。
- 旧版在排序和焦点改变时，从 AppKit 行索引取高亮位置。实测待整理、已归档、整理记录停在第一行，收据和恢复区则会缺色或清除不全。新实现由页面选择直接驱动行底色，视图复用时重新定位到实际行，回收时移走旧底色。
- 收据文件和识别结果按现有勾选状态着色。清单对比支持选中某条变更，以便追踪位置。安装包列表继续以整行底色表示当前查看的项目，以勾选框表示纳入归档的文件。
- 侧栏只关闭系统焦点外框。Tab 到另一项时以细的主题色标记焦点，点击或按方向键仍可导航，当前页面沿用原填充色。
- 行选择绘制取消了滚动通知和对所有可见行的遍历。插件库更新时省去构造临时行索引数组及比较列集合，复用未变的字体和列结构。

## 本机复验

通过 `FileRowRenderingTests` 对实际窗口中的文字和底色取样，覆盖中英文名称、数字列、双行变体、待整理、归档、整理记录、收据索引及勾选、恢复区和清单对比。安装包用 48 行验证窄窗口、反向排序、离屏和重新滚入。识别结果的勾选与清除也会检查实际整行底色。侧栏测试另采样原来的蓝框位置，并验证箭头仍能切页。

```sh
mkdir -p dist/build-23-stage/previews
PLUGIN_SHELF_NATIVE_UI=1 PLUGIN_SHELF_LIVE_READ=1 PLUGIN_SHELF_TEST_TRASH=1 \
  PLUGIN_SHELF_TEST_HOST_VOLUME=1 PLUGIN_SHELF_PREVIEW_DIRECTORY="$PWD/dist/build-23-stage/previews" \
  swift test -c release --disable-xctest --no-parallel
python3 scripts/benchmark.py run dist/performance-23/final --suite ui
python3 scripts/native-soak.py --seconds 600 --output dist/performance-23/validation/soak.log
DIST_DIR=dist/build-23-stage scripts/build-app.sh
DIST_DIR=dist/build-23-stage scripts/build-installer-pkg.py
python3 scripts/verify-build.py dist/build-23-stage
```

基准使用同一台 Mac、同一 Release 测量代码和相同窗口尺寸。对照源码为 `626da58`。插件库用 3,600 条合成插件，安装包用 1,500 个临时磁盘映像占位文件，测试不会挂载这些文件。原始输出保存在 `dist/performance-23`。

## 对照结果

基线在五个入口切换时复现系统蓝色边框。高亮失败也在实际窗口中复现。程序改选第二个安装包、归档项和整理批次时，构建 22 仍给第一行画底色。构建 23 通过深浅色、窄窗口、反向排序和滚动复用检查。旧版中文文件名的可见文字偏上 1.75 点，新版同样本为 0.75 点，六列两行的最大实测偏差为 1.25 点。双行变体整体对齐的通过阈值为 1.5 点。

在 Apple M4 Pro、macOS 15.5（24F74）、Swift 6.1.2 上交替执行三轮，每个构建在每项测量中有 48 个有效样本。耗时记录从输入到下一轮 AppKit 布局与绘制。

| 场景 | 构建 22 中位数 ms | 构建 23 中位数 ms | 构建 22 P95 ms | 构建 23 P95 ms |
| --- | ---: | ---: | ---: | ---: |
| 插件库选择 | 12.350 | 12.496 | 17.633 | 16.794 |
| 插件库输入筛选 | 27.502 | 26.316 | 42.624 | 43.223 |
| 插件库跳转滚动 | 10.349 | 10.740 | 11.562 | 12.220 |
| 安装包选择 | 22.487 | 22.484 | 23.763 | 24.668 |
| 安装包跳转滚动 | 38.589 | 38.658 | 40.809 | 40.239 |

原生 Release 全套执行 81 项，另有 11 项按环境开关跳过。Intel Release 在 Rosetta 执行 72 项，另有 20 项按环境开关跳过。归档、撤销、文件识别、勾选、恢复和原有列头排序均在隔离样本上复验。

最终源码另外做了三轮原生窗口回归，每轮四项均通过。10 分钟压力测试完成 6,533 次交互操作和 91 批临时插件隐藏与恢复，动作耗时 P95 为 46.0 毫秒。进程物理内存峰值及结束采样均为 88.9 MiB，构建 22 的峰值为 86.2 MiB。通用 App 的本机磁盘占用为 6,780 KiB，构建 22 为 6,784 KiB。基准、重复执行和压力测试的原始输出在 `dist/performance-23`。

## 打包与启动

本机已通过 Launch Services 启动 0.5.0 构建 23。通用 App 支持 arm64 和 x86_64，两个架构各完成一次只读扫描，均找到 309 个插件，扫描警告为 0。ZIP 与 PKG 解包后的 App 内容完全一致，App 采用临时签名，PKG 无开发者签名。构建 22 的 App、安装包、校验值和截图存档在 `dist/build-22`。

| 文件 | SHA-256 |
| --- | --- |
| `PluginShelf-0.5.0-universal.zip` | `4fdd3f673323c5383c055774b682a097a1176ed99d1f755e053e8ac8a4a523d6` |
| `PluginShelf-0.5.0-universal.pkg` | `f4882244f97c5039acc5d076ddc8ad8eeb01806abe3bc5c19129e632a4b3b5e9` |

GitHub 上的通用包构建已通过。截至本机交付，macOS 15 与 Xcode 27 的验证作业还在等待执行器。[GitHub Actions](https://github.com/simonli41/PluginShelf/actions/runs/47872243162)

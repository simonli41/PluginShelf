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

# 构建 24 的界面过渡

构建 23 是对照版本。切换页面时正文和标题的变化不同步，侧栏底色直接跳到目标，详情面板只做淡入，文件行底色立即变化。

## 实施计划

1. 用一组时序统一页面、安装包标签、详情面板和选择反馈。页面只保留当前内容，导航状态立即生效。
2. 保持搜索、排序和滚动的更新路径，限制动画的作用范围。文件列表只给可见的选中底色加短反馈，复用行视图时清除旧动画。
3. 在原生窗口测试初始显示、逐帧变化、快速切换、深浅主题、窄布局和系统减弱动态效果。复跑大列表测量和文件工作流。
4. 打包 Apple Silicon 与 Intel 通用版本，确认两种架构能启动，保留构建 23 供复核。

[Apple 动效设计指南](https://developer.apple.com/design/human-interface-guidelines/motion) · [SwiftUI 关键帧与插值](https://developer.apple.com/documentation/swiftui/controlling-the-timing-and-movements-of-your-animations) · [Apple 的动态效果无障碍测试](https://developer.apple.com/documentation/accessibility/testing-system-accessibility-features-in-your-app)

## 实现

| 交互 | 动效与状态 |
| --- | --- |
| 主页面 | 当前内容淡入并移动 8 点，0.24 秒归位。标题和正文共用同一过渡，窗口背景和工具栏稳定。过渡途中切页时，从当前帧继续，目标页立即可操作。 |
| 侧栏和标签 | 一个底色跟随侧栏选中项滑动，标签下方的短线随选择移动，约 0.25 秒收束。键盘焦点与无障碍选中状态即时更新。 |
| 安装包子页 | 待整理、已归档和整理记录用 5 点、0.20 秒的入场过渡。标签、目录操作和识别按钮留在原位。 |
| 详情面板 | 插件库和安装包的详情以 10 点的侧向位移和透明度配合展开或收起。 |
| 选中和勾选 | 底色在可见行的 Core Animation 图层上做 0.14 秒反馈。取消选择或回收行时立即清除旧图层。 |

自定义动效统一读取 SwiftUI 的 macOS 动态效果偏好。启用「减弱动态效果」后，两级页面、侧栏、标签、详情和行选择即时切换。页面关键帧只修改透明度和位移，列表数据仍使用原有更新路径。行高亮在独立图层上播放，搜索、滚动和排序无需等动画结束。

## 复验方法

在图形登录会话中运行。收据、恢复、安装包、预览样本和测试偏好分别使用临时数据。系统收据和已安装插件的自检为只读。

```sh
mkdir -p dist/build-24-stage/previews
PLUGIN_SHELF_NATIVE_UI=1 PLUGIN_SHELF_LIVE_READ=1 PLUGIN_SHELF_TEST_TRASH=1 \
  PLUGIN_SHELF_TEST_HOST_VOLUME=1 PLUGIN_SHELF_PREVIEW_DIRECTORY="$PWD/dist/build-24-stage/previews" \
  swift test -c release --disable-xctest --no-parallel
python3 scripts/benchmark.py run dist/performance-24/after --suite ui --skip-build
python3 scripts/native-soak.py --seconds 240 --output dist/performance-24/validation/soak.log
```

`MotionTests` 采样实际窗口里的中间帧，检查页面和侧栏到达预期位置。它分别核对 AppKit 与 SwiftUI 表格在选中时挂载的动画、行复用后的清理和减弱动态效果。测试表的交替行背景与正式列表配置一致，避免在取色时把灰底误计为选中。窗口回归还包含 45 毫秒间隔的快速切页、详情面板开合、排序、识别和归档后恢复。

## 本机结果

本机为 Apple M4 Pro、macOS 15.5（24F74）。Apple Silicon Release 执行了 84 项测试，另有 11 项按环境开关跳过。Intel Rosetta Release 启用原生窗口测试后执行了 80 项，另有 15 项按环境开关跳过。两组均通过。原生窗口的像素采样覆盖深浅主题，以及用隔离环境值触发的减弱动态效果。

一次 Apple Silicon 实测中，主页面位移由 8 点经 7.5、6、4 和 2 点后归位。侧栏远距离切换经 15、36.25、95、132.25 和 145 点到达约 162 点处。两者都测到了实际中间帧。侧栏在 Intel 的验收按帧等待最终状态，最多额外等待 220 毫秒，并核对唯一底色与无蓝框。详情区快速切换后，两张表的可用宽度均回到预期值。

用同一台 Mac 交替执行三组构建 23 和 24 的原生窗口基准，每项共 48 个样本。记录的是输入至测试窗口完成下一次布局和绘制调用的耗时。

| 交互 | 构建 23 中位数 ms | 构建 24 中位数 ms | 构建 23 P95 ms | 构建 24 P95 ms |
| --- | ---: | ---: | ---: | ---: |
| 插件库选择，3,600 条 | 13.456 | 13.096 | 17.925 | 17.719 |
| 插件库输入筛选，3,600 条 | 27.409 | 26.832 | 43.278 | 43.470 |
| 插件库跳转滚动，3,600 条 | 11.428 | 9.789 | 13.367 | 13.127 |
| 安装包选择，1,500 条 | 23.607 | 23.242 | 25.155 | 24.761 |
| 安装包跳转滚动，1,500 条 | 37.613 | 38.060 | 40.211 | 40.199 |

插件库复用同一份主题底色，回收和重绘表格行时跳过颜色转换。测量原始数据位于 `dist/performance-24/pairs`。

4 分钟压力测试执行 2,720 次交互操作和 38 批临时插件隐藏与恢复，动作耗时 P95 为 49.7 毫秒，测试进程物理内存峰值为 82.9 MiB。之后又执行了一轮 Apple Silicon 的四项动效回归，全部通过。

## 本机打包

App 为 0.5.0 构建 24，最低系统 macOS 15.0。本机通用包两个架构都链接 macOS 15.5 SDK，磁盘占用为 6,872 KiB，构建 23 为 6,780 KiB。Apple Silicon 和 Intel 二进制均运行了只读自检，各识别 309 个插件、0 条扫描警告。ZIP 和 PKG 解包后的 App 逐文件校验一致，App 使用本机临时签名，PKG 无开发者签名。

| 文件 | SHA-256 |
| --- | --- |
| `PluginShelf-0.5.0-universal.zip` | `507ea51b20e2c24c6771c32d2f7adaaa98a75f528ace3c856a06c745d1c240ac` |
| `PluginShelf-0.5.0-universal.pkg` | `bd0ca39b06a257697e90b4303bb27a797fd94a9c226555638e49b8f67e0f8142` |

构建 24 已从 `dist/PluginShelf.app` 通过 Launch Services 启动。`dist/previews/motion-preview.gif` 为合成文件样本上的原生窗口录制，覆盖主页面和安装包标签切换及行高亮。构建 23 的 App、安装包、校验值和截图保留在 `dist/build-23`。

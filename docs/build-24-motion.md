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

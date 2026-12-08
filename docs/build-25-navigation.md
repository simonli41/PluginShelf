# 构建 25 的切页流畅度

构建 24 切页时会重新挂载页面，主内容的透明度和位移由 SwiftUI 关键帧逐帧更新。侧栏切换和重建列表共用主线程。

## 实施计划

1. 用同一原生窗口流程分别在构建 24 和候选版点击侧栏，测量下一次布局和显示回调间隔。分别观察首次访问、反复切换和连续点击。
2. 复用常用页面的原生列表，限制常驻页面数量。把侧栏位移和主页面的淡入交给 Core Animation。
3. 在原生窗口复验深浅色、减弱动态效果、键盘导航、返回列表时的滚动位置和认领焦点。保留原始基准和已验证的本机包。

[Apple 的 SwiftUI 性能分析](https://developer.apple.com/documentation/xcode/understanding-and-improving-swiftui-performance) · [AppKit 宿主视图的布局选项](https://developer.apple.com/documentation/swiftui/nshostingview/sizingoptions)

## 实施

- 五个主页面各自在首次访问时创建。切到其他页面时，AppKit 隐藏原页面并释放其中的键盘焦点。再次打开时复用原生表格和浏览位置。窗口调整只改变当前页面宿主的尺寸。
- 侧栏底色由 Core Animation 的一个图层绘制，快速改选从当前显示位置继续。主内容使用单独的 0.15 秒淡入图层，页面几何固定。开启 macOS「减弱动态效果」后跳过这两项过渡。
- 清单差异随数据变化在后台计算，过期任务取消。读取安装收据时，后台同时准备收据日期和目录索引，完成后发布给界面。
- 如果离开安装包页面期间更换了子标签，下次进入会为新标签创建宿主。用独立的 20 秒压力测试复现并检查跨页和标签同时切换的问题，修复后执行 223 次操作，AppKit 重入警告为零。
- SwiftUI 列表改在下一次主队列执行时设置 AppKit 表格高亮样式，每张表只排一个设置任务。三轮导航基准共记录到 60 次旧版委托重入警告和 6 次新版警告。 [Core Animation 的当前显示状态](https://developer.apple.com/documentation/quartzcore/calayer/presentation())

## 基准

Apple M4 Pro、macOS 15.5 的原生窗口中准备了 3,600 条插件、1,500 个安装包、420 张收据、72 个恢复项目，以及 1,800 条清单变化。基准向同一窗口发送原生 AppKit 点击事件，并在主线程显示回调中确认目标表格已有可见行。显示回调采样使用实测 16.67 毫秒的周期，结果用于比较主线程响应。

| 场景 | 构建 24 | 构建 25 |
| --- | ---: | ---: |
| 首次巡览的列表就绪中位数 | 132.8 ms | 97.5 ms |
| 常规切页的列表就绪中位数 | 126.9 ms | 22.9 ms |
| 常规切页的列表就绪 P95 | 196.6 ms | 27.6 ms |
| 常规切页观察期间的显示回调间隔 P95 | 170.7 ms | 28.6 ms |
| 40 毫秒间隔点击时及时显示目标列表 | 46 / 90 | 90 / 90 |
| 测试结束时进程物理内存占用中位数 | 133.7 MiB | 141.0 MiB |

基线从提交 `ae9c2ab` 导出。每版三次独立启动，交替执行前后版本，各积累 90 次常规点击、90 次快速点击。首次巡览共有 15 次点击，包含返回启动时已展示的插件库。原始点击、回调和内存采样保存在 `dist/performance-25/pairs`。

```sh
python3 scripts/navigation-benchmark.py --source /path/to/build-24-source --revision ae9c2ab
python3 scripts/navigation-benchmark.py --output dist/validation/build-25-navigation.json
```

## 本机验收

原生窗口复验覆盖侧栏键盘与点击输入、同一原生列表再次显示、切回插件库时搜索框获得焦点、深浅色、动画途中缩放窗口、减弱动态效果、文件高亮、列头排序和安装包归档恢复。Apple Silicon Release 运行 86 项，另有 11 项环境开关测试跳过。通用 App 两个架构各完成一次只读自检，均找到 309 个插件且无扫描警告。ZIP 和 PKG 解包后的 App 内容一致。

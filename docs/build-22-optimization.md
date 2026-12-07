# 构建 22 的侧栏与资源优化

使用构建 21（源码 9f4fe85）作为对照。0.5.0 的下一构建号为 22。

## 问题与验收目标

用户报告选择「安装收据」后内容已切换，侧栏底色仍留在「插件库」。五个入口的页面、行底色、文字颜色和辅助功能语义需要由同一个选中值驱动。逐项点击、键盘选择、返回插件搜索及窗口明暗切换都要验证。

性能检查覆盖 SwiftUI 与 AppKit 的视图、插件与安装包扫描、收据数据库、恢复记录、包内资源以及发布构建。将速度、物理内存、安装体积和下载体积分开计量。应用体积以签名后 .app 的常规文件字节和分配的磁盘块为依据。不同架构与真实窗口的结果单独保留。

## 工作计划

1. 留下构建 21 的可运行成品、旧版测试证据和新测量的原始记录。复现侧栏问题并把高亮绑定到当前导航。
2. 测量系统收据读取、同目录重复扫描、大列表选中与筛选、窗口滚动、界面生命周期及内存占用。尝试改造热点，按同一工作流做 A/B 实测。
3. 检查 Mach-O 段、符号、资源和两种架构的打包开销。评估发布符号处理及按大小优化的效果，分别核对最低系统、图标、签名和功能。
4. 反复执行隔离文件测试、实际窗口像素核对、基础回归、长时间 AppKit 操作和 macOS 15、27 的 CI。逐项报告实测倍数及仍存的开销。

开发基线不使用真实插件做移动操作。收据实测只读取系统数据库，写入与恢复测试使用独立目录。[Apple 的原生表格视图](https://developer.apple.com/documentation/appkit/nstableview) · [Apple 的应用大小优化说明](https://developer.apple.com/documentation/xcode/doing-basic-optimization-to-reduce-your-app-s-size)

## 实现与维护

| 范围 | 变更及核对点 |
| --- | --- |
| 左侧导航 | 在构建 21 复现「安装收据」标题与「插件库」底色同时出现。原来的导航模型和 AppKit 列表行分别管理文字与背景。现在 `ShelfSidebarNavigation` 的文字、底色、辅助功能选中状态都读取 `Model.page`。方向键在侧栏获得焦点时切页，两组五项共享同一顺序。 |
| 插件库 | `ShelfNativeTable` 只为屏幕附近的行生成可复用的 AppKit 单元。复制路径、Finder 定位、分类、保护、多选及列头排序继续使用原有模型。纯文字列只创建一个标签。显示数据或配色变化时重新读取单元，调整选中项时按标识同步。 |
| 目录索引 | 产品系列保存插件下标，需要展示时才取完整条目。安装包页直接投影文件标识，避免为了追踪选择复制整份文件列表。 |
| 安装收据 | 首次扫描使用至多四个任务查询 `pkgutil`，合并后维持包标识顺序。每个任务及时释放读入的载荷文本，界面按批更新进度。再次扫描仍读系统包标识列表。对布局与 `.plist`、`.bom` 文件版本一致的条目，复用当前进程内的结果。缺失、变化、链接或读取失败会交回 `pkgutil`。收据明细、文件归属和移除继续查询实时系统记录。 |
| 清单对比 | 以路径索引旧清单，只对实际新增、移除和变更排序。清单中重复路径取最后一条。内容对比仍使用名称、格式、范围、版本、标识、修改时间及链接状态。 |
| 发布包 | 合成通用二进制后清理本地符号和调试段，再签名。本机构建使用 ad hoc 签名。0.4.7 图标按原始字节打包，包内文件清单和两个架构分别核验。 |
| 写入流程 | 识别、挂载、归档、恢复、授权批量移动以及宿主隐藏依赖原有工作流。验收逐项检查副作用、失败和取消后状态。临时样本之外的系统插件仅参与只读扫描。 |

## 验收与故障定位

1. 在同一台图形登录的 Mac，分别保留对照源码、App、ZIP、PKG 和图标校验值。以同一发行优化等级运行测试。计时前让机上其他构建结束，记录操作系统、芯片、Swift、原始样本、结果校验值与中位数和 P95。
2. 每种主题逐项点击侧栏，核对主标题与唯一选中底色。再按方向键、从搜索快捷键回到插件库并改变窗口外观。用窄窗、普通窗口和宽窗检查滚动和详情。测试从真实窗口截图定位中文标签并取样底色。
3. 点击六种插件列头并反转选中列的方向。核对原选择、右键菜单和多选。再进入安装包，执行选择管理目录、识别、按列排序、筛选、勾选、归档及撤销。用固定哈希验证恢复的样本内容。
4. 对现有安装数据库做只读收据首扫和多次复扫。数据签名涵盖包标识、版本、时间、基路径、插件根路径与警告。缓存回归使用临时收据文件，覆盖重装、缺失、链接、切换布局和移除。
5. 使用原生 AppKit 运行循环做持续窗口操作，记录 30 秒一次的 Mach task physical footprint、执行次数、找回次数和未恢复的样本数量。与同一负载的对照过程比较。用 Release 功能回归再检查只读扫描和安装包识别。验证 Apple 芯片与 Intel 切片、完整签名、链接 SDK、最低系统和产品版本。

```sh
mkdir -p dist/build-22/previews
PLUGIN_SHELF_NATIVE_UI=1 PLUGIN_SHELF_LIVE_READ=1 PLUGIN_SHELF_TEST_TRASH=1 \
  PLUGIN_SHELF_TEST_HOST_VOLUME=1 PLUGIN_SHELF_PREVIEW_DIRECTORY="$PWD/dist/build-22/previews" \
  swift test --disable-xctest --no-parallel
python3 scripts/benchmark.py run dist/performance-22/final --ui
python3 scripts/benchmark.py compare dist/performance/verified/benchmark.json dist/performance-22/final/benchmark.json
PLUGIN_SHELF_RECEIPT_BENCH=1 swift test -c release --disable-xctest --filter performanceLiveReceiptDiscovery
python3 scripts/native-soak.py --seconds 1200 --output dist/performance-22/validation/native-soak-20min.log
DIST_DIR=dist/build-22 scripts/build-app.sh
DIST_DIR=dist/build-22 scripts/build-installer-pkg.py
python3 scripts/verify-build.py dist/build-22
```

原生交互套件逐个运行以保持窗口和面板焦点。脱离图形登录的 CI 运行隔离文件测试和构建产物扫描。构建 27 SDK 的产物另用 `xcrun vtool -show-build` 检查。回归时从读取到写入逐层定位。页面高亮先看 `Model.page`，慢查询再区分模型筛选耗时和窗口布局耗时，恢复异常先核对独立样本的日志与身份。

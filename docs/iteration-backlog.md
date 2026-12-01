# PluginShelf 独立迭代记录

此记录随 `codex/independent-iteration` 分支保存。发现的需求按来源、用户价值、实现和验证逐项记录。未完成的条目持续跟进，完成后保留记录。

## 2026-12-01

本轮上游是 `codex/liquid-glass-installer-shelf` 的 `bced5bd`，即包含安装包整理的 0.4.7 整合版。检查了仓库 Issues、PR 和 Actions。本轮改进来自清单操作实测和 GitHub Actions 的运行提示。 [上游提交](https://github.com/simonli41/PluginShelf/commit/bced5bdb9668878cac76e3eb75c5246a356e43f6)

| 需求 | 来源与用户价值 | 实现与验证 |
| --- | --- | --- |
| 扫描完成后再保存清单 | 菜单可在首次扫描时导出空清单，刷新时可能保存旧结果。 [原 PR](https://github.com/simonli41/PluginShelf/pull/1) | 已移植至整合版。对比页显示进度，菜单和快捷键与页面共用可用条件。首次扫描、刷新前后及旧基准保留均通过回归测试。 |
| 暂停对比不完整的扫描 | 临时用普通文件占用 AU 目录后，旧实现会把目录里的插件当成已移除。 | 已实现。暂停清单对比和更新基准，部分结果仍可导出并提示范围。实测检查了旧基准、恢复后的对比和提示界面。 |
| 更新 GitHub Actions 的 Node 运行时 | 原兼容性流程触发 Node.js 20 弃用警告。 [此前检查](https://github.com/simonli41/PluginShelf/actions/runs/46550162055) | 已将 checkout、上传和下载步骤改用原生 Node.js 24 的版本。迁移范围仅限独立分支的 GitHub 工作流。 |
| 在 GitHub 验证 InstallerShelf 独立测试 | 主包测试覆盖安装包页面的集成流程，独立包另外覆盖压缩包识别、日志恢复和并发归档。 | 已将独立包测试接入现有 macOS 15 和 27 矩阵，本地 14 项通过。 |

本机 macOS 15.5 主包 24 项、InstallerShelf 独立包 14 项全通过。通用 ZIP 解压后通过双架构签名校验，Apple Silicon 与 Rosetta 的只读扫描均与上游一致。同机同工具链的 ZIP 从 3,591,846 字节到 3,599,833 字节，增加 7,987 字节（0.22%），无新增运行时依赖。 [独立分支运行记录](https://github.com/simonli41/PluginShelf/actions?query=branch%3Acodex%2Findependent-iteration)

# 来源与裁剪规则

本仓由 `tools/build-all.sh` 从下面三个上游提交生成，可以随时用同样的脚本重新生成。

| 上游仓库 | 提交 | 取用内容 |
|---|---|---|
| cann/cannbot | `493245a29e7d2c10bfec9c281d5030120d2096cf` | 4 个插件目录、`plugins-official/LICENSE`、`script/` 下的统一安装器、根 `LICENSE`、`.gitattributes`、`.gitmodules` |
| cann/cannbot-skills | `2d977accf8c8a67b2c1c70ea66ffc1ffe3e` | 37 个 skill（见 `tools/skill-paths.txt`），放在子模块仓库 `CANNBot-skills` |
| cann/cannbot-knowledge | 见知识仓 `TRIMMED.md` | 算子相关的知识域，放在 `CANNBot-knowledge` |

没有带过来的部分：其余插件、marketplace 清单、`dsh/`（CANNBot 工作台的 DSH 插件）、`harness/`、
`docs/`、`tests/`、`script/` 下的测试与打包脚本、`.gitcode/`；skills 仓和知识仓里与这 4 个插件无关的内容。

## skill 闭包是怎么定的

由上游声明推导，不写死清单：4 个插件的 `AGENTS.md`、`agents/*.md` frontmatter 里的 `skills:`，
加上各自的 `plugin-sources.json`。`tools/skill-closure.py` 每次同步时重新推导并输出清单。

## 相对上游的改动

除下表列出的配置类改动（以及下一节的临时补丁）外，插件代码、prompt、工作流与上游一致。改动都由 `tools/apply_patches.py` 套用，每个锚点必须恰好命中一次：

| 编号 | 文件 | 内容 |
|---|---|---|
| C1 | `triton-op-generator/plugin-install.json`、`triton-auto-evolve/plugin-install.json` | 知识库地址指向 `https://github.com/xxzz1105/CANNBot-knowledge.git` |
| C2 | `tilelang2ascendc-ops-generator/init.sh` | 默认知识库地址同上（`CANNBOT_KNOWLEDGE_REPO_URL` 仍可覆盖） |
| C4 | `ascendc-ops-perf-evolution/init.sh` | 知识安装脚本地址和默认知识库地址同上 |
| C5 | `triton-auto-evolve/plugin-sources.json` | 去掉两条上游已不存在的 skill 路径（上游修正后自动不再套用） |
| C8 | `tilelang2ascendc-ops-generator/init.sh` | 透传 `CANNBOT_SKIP_KNOWLEDGE_RESOURCES`，不设置时行为不变 |

此外 `.gitmodules` 的子模块地址由上游的 cannbot-skills 换成了 `../CANNBot-skills.git`。

## 尚未合入上游的改动（临时）

下面列出的改动来自已向上游提交、尚未合入的 PR，由 `build-main.sh` 用 `git apply` 原样套用，补丁文件在 `tools/patches/`。
上游合入后，同样的内容已经包含在导出的上游文件里，补丁自动跳过，这一节随之消失。

| PR | 文件 | 内容 |
|---|---|---|
| cann/cannbot [#648](https://gitcode.com/cann/cannbot/pull/648) | `tilelang2ascendc-ops-generator/init.sh`、`quickstart.md` | DSH 项目级安装补 asc-devkit 软链：工程根多一个指向 asc-devkit 的软链，官方文档路径 `asc-devkit/docs/…` 可以查阅；健康检查在软链缺失时告警；安装完成提示里的派发协议适配器改为绝对路径；quickstart 同步 |

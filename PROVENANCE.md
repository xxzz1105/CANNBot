# 来源与裁剪规则

本仓由 `tools/build-all.sh` 从下面三个上游提交生成，可以随时用同样的脚本重新生成。

| 上游仓库 | 提交 | 取用内容 |
|---|---|---|
| cann/cannbot | `6ddb48eb0608cfed7bcdfad2da42efe20be46291` | 4 个插件目录、`plugins-official/LICENSE`、`script/` 下的统一安装器、根 `LICENSE`、`.gitattributes`、`.gitmodules` |
| cann/cannbot-skills | `18968a848a66faf5ff9d95ebb0b61e5ebe280dd9` | 37 个 skill（见 `tools/skill-paths.txt`），放在子模块仓库 `CANNBot-skills` |
| cann/cannbot-knowledge | 见知识仓 `TRIMMED.md` | 算子相关的知识域，放在 `CANNBot-knowledge` |

没有带过来的部分：其余插件、marketplace 清单、`dsh/`（CANNBot 工作台的 DSH 插件）、`harness/`、
`docs/`、`tests/`、`script/` 下的测试与打包脚本、`.gitcode/`；skills 仓和知识仓里与这 4 个插件无关的内容。

## skill 闭包是怎么定的

由上游声明推导，不写死清单：4 个插件的 `AGENTS.md`、`agents/*.md` frontmatter 里的 `skills:`，
加上各自的 `plugin-sources.json`。`tools/skill-closure.py` 每次同步时重新推导并输出清单。

## 相对上游的改动

插件代码、prompt、工作流与上游一致。改动都由 `tools/apply_patches.py` 套用，每个锚点必须恰好命中一次：

| 编号 | 文件 | 内容 |
|---|---|---|
| C1 | `triton-op-generator/plugin-install.json`、`triton-auto-evolve/plugin-install.json` | 知识库地址指向 `https://github.com/xxzz1105/CANNBot-knowledge.git` |
| C2 | `tilelang2ascendc-ops-generator/init.sh` | 默认知识库地址同上（`CANNBOT_KNOWLEDGE_REPO_URL` 仍可覆盖） |
| C4 | `ascendc-ops-perf-evolution/init.sh` | 知识安装脚本地址和默认知识库地址同上 |
| C5 | `triton-auto-evolve/plugin-sources.json` | 去掉两条上游已不存在的 skill 路径（上游修正后自动不再套用） |
| C8 | `tilelang2ascendc-ops-generator/init.sh` | 透传 `CANNBOT_SKIP_KNOWLEDGE_RESOURCES`，不设置时行为不变 |

此外 `.gitmodules` 的子模块地址由上游的 cannbot-skills 换成了 `../CANNBot-skills.git`。

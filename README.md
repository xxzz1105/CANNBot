# CANNBot · 算子生成插件（GitHub 分发版）

本仓从 [cann/cannbot](https://gitcode.com/cann/cannbot) 中抽取了 4 个算子生成相关的插件，
放在 GitHub 上，便于下载使用。插件不限于 OpenCode，可以装到不同的 AI 编程工具里，
目前提供 OpenCode 和 DeepSeek Harness（DSH）两种安装方式。
上游开发、Issue 和 PR 仍在 GitCode，本仓只做分发，来源提交与裁剪规则见 [PROVENANCE.md](PROVENANCE.md)。

| 插件 | 目录 | 用途 |
|---|---|---|
| `tilelang2ascendc-ops-generator` | `plugins-community/` | 从算子描述出发，经 TileLang / design.md 设计表达转译成 Ascend C 算子（7 Phase 工作流） |
| `triton-op-generator` | `plugins-official/` | Triton-Ascend 算子生成与优化 |
| `triton-auto-evolve` | `plugins-community/` | Triton-Ascend 算子多智能体迭代优化 |
| `ascendc-ops-perf-evolution` | `plugins-community/` | 已有 Ascend C 算子的多轮进化优化 |

目前只有 `tilelang2ascendc-ops-generator` 提供安装说明；其余三个插件上游仍在修改，暂不提供。

## 仓库组成

| 仓库 | 作用 | 获取方式 |
|---|---|---|
| 本仓（`CANNBot`） | 4 个插件 + 统一安装器（`script/`）+ 同步工具（`tools/`） | `git clone --recurse-submodules` |
| `CANNBot-skills` | 插件依赖的 skill，作为子模块挂在 `vendor/cannbot-skills` | 随主仓的 `--recurse-submodules` 一起克隆 |
| `CANNBot-knowledge` | 知识库（只含算子相关内容的裁剪版） | 安装时由安装器自动克隆，不需要手动下载 |

三者都只保留与这 4 个插件相关的部分，其余插件、skill 和知识没有带过来。

## 环境要求

- `git`、`bash`、`python3`（≥ 3.10）
- OpenCode 或 DeepSeek Harness（DSH）
- 生成、编译、运行算子需要 CANN Toolkit 和 NPU

## 安装

**1. 克隆**

```bash
git clone --recurse-submodules https://github.com/xxzz1105/CANNBot.git ~/CANNBot
```

**2. 安装 tilelang2ascendc-ops-generator**

OpenCode：

```bash
cd /path/to/operator-project
CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
  bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh project opencode
```

DSH：

```bash
cd /path/to/operator-project
CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
  bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh project dsh
```

两种方式都可以用位置参数或 `--target <dir>` 指定目标目录。
安装成功的标志是最后出现 `✓ CANNBot tilelang2ascendc-ops-generator installed successfully!`。

**3. 启动**

在算子工程里启动对应的工具：OpenCode 执行 `opencode`，DSH 执行 `dsh`。

示例输入：`生成ascendC算子，npu=0，算子描述文件为 /path/to/op.py，输出到 /path/to/output/`

**DSH 的补充说明**

- 安装位置是工程根下的 `.dsh/skills/` 和 `.dsh/agents/`，插件的编排指令在工程根的 `AGENTS.md`。工程根还会多一个指向 asc-devkit 的软链 `asc-devkit/`，插件按相对路径 `asc-devkit/docs/…` 引用官方文档，不要删。DSH 下不安装 hooks。
- 不指定目标目录时，装到当前目录所在的 git 仓库根；当前目录不在 git 仓库里，就装到当前目录。也可以用环境变量 `CANNBOT_PROJECT_ROOT` 指定。
- 工程根已经有 `AGENTS.md` 时，安装器不会覆盖它，这时插件的编排指令不会加载。需要手动把 `~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/AGENTS.md` 的内容合并进去。
- 想对本机所有工程生效，用全局级安装，装到 `$DSH_HOME`（默认 `~/.dsh`）：

  ```bash
  CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
    bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh global dsh
  ```

- 插件自带一个可选的派发协议适配器，只向 `$DSH_HOME/AGENTS.md` 写入一个受管块，重复执行结果不变：

  ```bash
  bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/dsh/install.sh      # 写入
  bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/dsh/uninstall.sh    # 移除
  ```

  详情见插件目录下的 `dsh/README.md`。

## 更新

每次发布都接在上一次之上，`git pull` 可以直接快进：

```bash
git -C ~/CANNBot pull --recurse-submodules
```

然后在工程里重新执行安装命令。

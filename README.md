# CANNBot · 算子生成插件（GitHub 分发版）

本仓从 [cann/cannbot](https://gitcode.com/cann/cannbot) 中抽取了 4 个算子生成相关的插件，
放在 GitHub 上，便于用 OpenCode 等客户端下载使用。上游开发、Issue 和 PR 仍在 GitCode，
本仓只做分发，来源提交与裁剪规则见 [PROVENANCE.md](PROVENANCE.md)。

| 插件 | 目录 | 用途 |
|---|---|---|
| `tilelang2ascendc-ops-generator` | `plugins-community/` | 从算子描述出发，经 TileLang / design.md 设计表达转译成 Ascend C 算子（7 Phase 工作流） |
| `triton-op-generator` | `plugins-official/` | Triton-Ascend 算子生成与优化 |
| `triton-auto-evolve` | `plugins-community/` | Triton-Ascend 算子多智能体迭代优化 |
| `ascendc-ops-perf-evolution` | `plugins-community/` | 已有 Ascend C 算子的多轮进化优化 |

## 仓库组成

| 仓库 | 作用 | 获取方式 |
|---|---|---|
| 本仓（`CANNBot`） | 4 个插件 + 统一安装器（`script/`）+ 同步工具（`tools/`） | `git clone --recurse-submodules` |
| `CANNBot-skills` | 插件依赖的 skill，作为子模块挂在 `vendor/cannbot-skills` | 随主仓的 `--recurse-submodules` 一起克隆 |
| `CANNBot-knowledge` | 知识库（只含算子相关内容的裁剪版） | 安装时由安装器自动克隆，不需要手动下载 |

三者都只保留与这 4 个插件相关的部分，其余插件、skill 和知识没有带过来。

## 环境要求

- `git`、`bash`、`python3`（≥ 3.10）
- OpenCode
- Node.js ≥ 20（只有走统一安装器的插件需要：`triton-op-generator`，以及用 `script/bin/cannbot.js` 安装的其他插件）
- 生成、编译、运行算子需要 CANN Toolkit 和 NPU

三个仓都是私有时，克隆前先配置 GitHub 凭证（用户名 + 对这三个仓有读权限的 PAT）：

```bash
git config --global credential.helper store
```

## 安装

**1. 克隆**（必须用 `git clone`；ZIP 下载会丢掉子模块，也会破坏 skill 里的软链）

```bash
git clone --recurse-submodules https://github.com/xxzz1105/CANNBot.git ~/CANNBot
```

**2. 安装 tilelang2ascendc-ops-generator 到算子工程**

```bash
cd /path/to/operator-project
CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
  bash ~/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh project opencode
```

安装成功的标志是最后出现 `✓ CANNBot tilelang2ascendc-ops-generator installed successfully!`。
不传目标目录时装到当前目录；也可以用位置参数或 `--target <dir>` 指定。

**3. 启动**

```bash
opencode
```

示例输入：`生成ascendC算子，npu=0，算子描述文件为 /path/to/op.py，输出到 /path/to/output/`

**其他三个插件**

```bash
export CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1

# triton-op-generator：<ws> 是工作目录；不传会装进克隆目录自身
bash ~/CANNBot/plugins-official/triton-op-generator/init.sh project opencode /path/to/workspace

# triton-auto-evolve：目标默认当前目录
bash ~/CANNBot/plugins-community/triton-auto-evolve/init.sh project opencode /path/to/workspace

# ascendc-ops-perf-evolution：自带 init.sh 的 project 级是装进插件目录自身，
# 要装进自己的工程请用统一安装器
node ~/CANNBot/script/bin/cannbot.js install ascendc-ops-perf-evolution \
  --tool opencode --source ~/CANNBot --target /path/to/workspace
```

## 更新

每次发布都接在上一次之上，`git pull` 可以直接快进：

```bash
git -C ~/CANNBot pull --recurse-submodules
```

然后在工程里重新执行安装命令。只有 `tilelang2ascendc-ops-generator` 的自带安装器用的是主仓钉住的 skill 版本，
需要这一步；其余三个插件走统一安装器，每次安装都会自动取 skill 子仓的最新版，不依赖这一步。`triton-auto-evolve` 的自带安装器以 root 运行过的话，先解除它对插件目录设置的不可变属性，否则 `git pull` 会失败：

```bash
chattr -i -R ~/CANNBot/plugins-community/triton-auto-evolve/hooks ~/CANNBot/plugins-community/triton-auto-evolve/skills/triton-agent-loop
```

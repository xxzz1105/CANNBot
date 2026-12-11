# tools/ — 同步与验证工具

把上游 GitCode 的内容同步到 GitHub 分发版，并在发布前做验证。所有脚本只读上游仓库，
用 `git archive` 导出指定路径，不做整仓检出，也不包含任何代理或 TLS 设置。

| 文件 | 作用 |
|---|---|
| `refresh-upstream.sh` | 取三个上游仓 master 的最新内容（浅克隆，首次自动创建），并汇总与基线的差异 |
| `skill-closure.py` | 从上游声明推导 4 个插件依赖的 skill 闭包和软依赖，生成 `skill-paths.txt` |
| `skill-paths.txt` | 当前闭包的路径清单（由 `skill-closure.py` 生成，不要手改） |
| `build-skills.sh` | 导出 skill 闭包，做成 skills 子仓（`CANNBot-skills.git`） |
| `build-knowledge.sh` | 导出知识仓的算子相关部分，做成 `CANNBot-knowledge.git`，并用上游工具校验索引 |
| `build-main.sh` | 导出插件和统一安装器，套用改动，做成主仓 `CANNBot.git`（skills 以 gitlink 登记） |
| `build-all.sh` | 按依赖顺序把上面三步串起来 |
| `apply_patches.py` | 套用相对上游的改动 C1、C2、C4、C5、C8；每个锚点必须恰好命中一次，否则不写入任何文件 |
| `smoke.sh` | 在沙箱里对带子模块的克隆跑安装冒烟（四种客户端布局 + tilelang2ascendc-ops-generator 单测） |
| `readme-flow.sh` | 照主仓 README 的安装步骤逐字执行一遍（含知识仓索引和 asc-devkit 克隆），验证用户视角的真实流程 |
| `publish.sh` | 把三个仓推送到 GitHub；凭证只从环境变量 `GH_TOKEN` 读取 |
| `lib.sh` | 构建脚本共用的函数（被 source） |
| `repo/` | 主仓的 `README.md` 和 `.gitignore` 模板 |

## 发布流程

```bash
# 1) 刷新上游（浅克隆，首次自动创建缓存）
bash tools/refresh-upstream.sh

# 2) 推导闭包、构建三个仓（bare，目录名与 GitHub 仓库名一致）。接在已发布的历史之上
PREVIOUS_BASE=https://github.com/xxzz1105 bash tools/build-all.sh /path/to/out

# 3) 冒烟：克隆出来、带上子模块，再跑
git clone --recurse-submodules file:///path/to/out/CANNBot.git /path/to/clone
bash tools/smoke.sh /path/to/clone

# 4) 推送
GH_TOKEN=<PAT> bash tools/publish.sh /path/to/out
```

发布前再做一次用户视角的验证（约 10 分钟，会真的克隆 asc-devkit 和构建知识索引）：

```bash
bash tools/readme-flow.sh
```

冒烟（`smoke.sh`）为了快，用空目录占位跳过了 asc-devkit 的克隆；真实流程里的这一步由 `readme-flow.sh` 覆盖。

主仓克隆出来后 `tools/` 就在仓库里，以上命令在克隆目录里执行即可。首次发布不带 `PREVIOUS_BASE`（生成根提交）；
之后每次都带上，新提交才会接在已发布的 `master` 之上，用户的 `git pull` 才能快进。
`publish.sh` 在远端历史与本地不一致时会拒绝推送。

三个仓需要先在 GitHub 上建好：空的私有仓，不要用 README 或 `.gitignore` 初始化。

本地演练时把 `KNOWLEDGE_REPO_URL` 指向输出目录里的 `file://` 地址，克隆时加 `-c protocol.file.allow=always`，
冒烟带上 `--with-knowledge <同一地址>`。

## 用户拿到的为什么是最新版

- 走统一安装器的三个插件（`triton-op-generator`、`triton-auto-evolve`、`ascendc-ops-perf-evolution`），以及
  `triton-auto-evolve` 的自带安装器：每次安装都会取 skills 子仓 `origin/master` 的最新提交，不依赖主仓钉住的版本。
- `tilelang2ascendc-ops-generator` 的自带安装器用的是主仓钉住的版本，用户 `git pull --recurse-submodules` 后才是最新。
- 上游 GitCode 的更新要先跑上面的发布流程，才会出现在 GitHub。

## 环境变量

| 变量 | 用于 | 默认值 |
|---|---|---|
| `DEST` | `refresh-upstream.sh`：三个上游仓的缓存目录 | `$HOME/.cache/cannbot-upstream` |
| `UPSTREAM_BASE` | `refresh-upstream.sh`：上游 URL 前缀 | `https://gitcode.com/cann` |
| `UPSTREAM_DIR` | `build-all.sh`：三个上游仓所在目录 | 同 `DEST` |
| `CANNBOT_REPO`、`SKILLS_REPO`、`KNOWLEDGE_REPO` | 各构建脚本的来源仓 | `$UPSTREAM_DIR/<仓>.git` |
| `PREVIOUS_BASE` | `build-all.sh`：上一版三个仓所在的 URL 前缀 | 无（见上） |
| `KNOWLEDGE_REPO_URL` | 写进插件的知识库地址 | `https://github.com/xxzz1105/CANNBot-knowledge.git` |
| `BASE_CANNBOT`、`BASE_SKILLS`、`BASE_KNOWLEDGE` | `refresh-upstream.sh`：差异汇总的基线（上次发布对应的提交号） | 上次刷新看到的尖端 |
| `SKIP_INDEX_CHECK=1` | `build-all.sh`：跳过知识仓索引校验 | 关 |
| `GH_TOKEN` | `publish.sh`：GitHub PAT | 必填 |
| `FORCE=1` | `publish.sh`：远端历史不是本地祖先时仍然推送 | 关 |

## 用户拿到的为什么是最新版

- 走统一安装器的三个插件（`triton-op-generator`、`triton-auto-evolve`、`ascendc-ops-perf-evolution`），以及
  `triton-auto-evolve` 的自带安装器：每次安装都会取 skills 子仓 `origin/master` 的最新提交，不依赖主仓钉住的版本。
- `tilelang2ascendc-ops-generator` 的自带安装器用的是主仓钉住的版本，用户 `git pull --recurse-submodules` 后才是最新。
- 上游 GitCode 的更新要先跑上面的发布流程，才会出现在 GitHub。

## 环境变量

| 变量 | 用于 | 默认值 |
|---|---|---|
| `DEST` | `refresh-upstream.sh`：三个上游仓的缓存目录 | `$HOME/.cache/cannbot-upstream` |
| `UPSTREAM_BASE` | `refresh-upstream.sh`：上游 URL 前缀 | `https://gitcode.com/cann` |
| `UPSTREAM_DIR` | `build-all.sh`：三个上游仓所在目录 | 同 `DEST` |
| `CANNBOT_REPO`、`SKILLS_REPO`、`KNOWLEDGE_REPO` | 各构建脚本的来源仓 | `$UPSTREAM_DIR/<仓>.git` |
| `PREVIOUS_BASE` | `build-all.sh`：上一版三个仓所在的 URL 前缀 | 无（见上） |
| `KNOWLEDGE_REPO_URL` | 写进插件的知识库地址 | `https://github.com/xxzz1105/CANNBot-knowledge.git` |
| `BASE_CANNBOT`、`BASE_SKILLS`、`BASE_KNOWLEDGE` | `refresh-upstream.sh`：差异汇总的基线（上次发布对应的提交号） | 上次刷新看到的尖端 |
| `SKIP_INDEX_CHECK=1` | `build-all.sh`：跳过知识仓索引校验 | 关 |
| `GH_TOKEN` | `publish.sh`：GitHub PAT | 必填 |
| `FORCE=1` | `publish.sh`：远端历史不是本地祖先时仍然推送 | 关 |

上游内容缓存在 `$DEST` 下，是三个浅克隆的 bare 仓（只有 master 的最新提交，不拉整仓历史），
`refresh-upstream.sh` 首次运行时自动创建，换机器或缓存丢失后重跑一次即可。

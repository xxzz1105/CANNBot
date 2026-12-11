#!/usr/bin/env bash
# 从上游 cannbot 的指定提交导出主仓内容，做成一个 bare 仓（分支 master）。
#   - 导出 4 个插件、统一安装器、LICENSE 等；skill 不落盘，只以 gitlink 指向 skills 子仓
#   - 加入 README.md、.gitignore、PROVENANCE.md 和 tools/
#   - 用 apply_patches.py 套用相对上游的改动
# 用法：
#   bash build-main.sh <cannbot-sha> <skills-sha> <out-bare-repo>
# 环境变量：
#   CANNBOT_REPO        来源仓（默认 refresh-upstream.sh 的输出目录）
#   SKILLS_COMMIT       skills 子仓的提交号，写进子模块 gitlink（必填）
#   KNOWLEDGE_REPO_URL  见 apply_patches.py
#   PREVIOUS            上一版主仓的地址；给了就把新提交接在它的 master 之上（见 lib.sh 的 continue_history）
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CANNBOT_REPO="${CANNBOT_REPO:-/tmp/cannbot-os-plan/upstream/cannbot.git}"
CANNBOT_SHA="${1:?usage: build-main.sh <cannbot-sha> <skills-sha> <out-bare-repo>}"
SKILLS_SHA="${2:?usage: build-main.sh <cannbot-sha> <skills-sha> <out-bare-repo>}"
OUT="${3:?usage: build-main.sh <cannbot-sha> <skills-sha> <out-bare-repo>}"
[ -n "${SKILLS_COMMIT:-}" ] || { echo "SKILLS_COMMIT is required (output of build-skills.sh)" >&2; exit 1; }
[ -e "$OUT" ] && { echo "refusing to overwrite existing path: $OUT" >&2; exit 1; }

PLUGINS="plugins-community/tilelang2ascendc-ops-generator plugins-community/ascendc-ops-perf-evolution plugins-community/triton-auto-evolve plugins-official/triton-op-generator"
MAIN_PATHS="$PLUGINS plugins-official/LICENSE script/bin script/lib script/package.json script/index.js script/LICENSE script/README.md LICENSE .gitattributes .gitmodules"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cannbot-main-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
TREE="$WORK/tree"; mkdir -p "$TREE"

# 1) 上游内容
git -C "$CANNBOT_REPO" archive --format=tar "$CANNBOT_SHA" -- $MAIN_PATHS | tar -x -C "$TREE" --no-same-owner

# 2) 子模块地址：沿用上游 .gitmodules，只把 URL 换成同账号下的 skills 子仓（相对地址，镜像到别处也能解析）
GREPO="${KNOWLEDGE_REPO_URL:-https://github.com/xxzz1105/CANNBot-knowledge.git}"
grep -q 'url = https://gitcode.com/cann/cannbot-skills.git' "$TREE/.gitmodules" \
  || { echo "ANCHOR MISMATCH in .gitmodules" >&2; exit 1; }
sed -i 's#url = https://gitcode.com/cann/cannbot-skills.git#url = ../CANNBot-skills.git#' "$TREE/.gitmodules"

# 3) 文档、忽略规则、工具
cp "$HERE/repo/README.md" "$TREE/README.md"
cp "$HERE/repo/.gitignore" "$TREE/.gitignore"
mkdir -p "$TREE/tools"
for f in "$HERE"/*; do
  name="$(basename "$f")"
  case "$name" in repo|__pycache__) continue ;; esac
  cp -a "$f" "$TREE/tools/"
done
rm -rf "$TREE/tools/__pycache__"
SKILL_COUNT="$(wc -l < "$HERE/skill-paths.txt")"
cat > "$TREE/PROVENANCE.md" <<EOF
# 来源与裁剪规则

本仓由 \`tools/build-all.sh\` 从下面三个上游提交生成，可以随时用同样的脚本重新生成。

| 上游仓库 | 提交 | 取用内容 |
|---|---|---|
| cann/cannbot | \`$CANNBOT_SHA\` | 4 个插件目录、\`plugins-official/LICENSE\`、\`script/\` 下的统一安装器、根 \`LICENSE\`、\`.gitattributes\`、\`.gitmodules\` |
| cann/cannbot-skills | \`$SKILLS_SHA\` | ${SKILL_COUNT} 个 skill（见 \`tools/skill-paths.txt\`），放在子模块仓库 \`CANNBot-skills\` |
| cann/cannbot-knowledge | 见知识仓 \`TRIMMED.md\` | 算子相关的知识域，放在 \`CANNBot-knowledge\` |

没有带过来的部分：其余插件、marketplace 清单、\`dsh/\`（CANNBot 工作台的 DSH 插件）、\`harness/\`、
\`docs/\`、\`tests/\`、\`script/\` 下的测试与打包脚本、\`.gitcode/\`；skills 仓和知识仓里与这 4 个插件无关的内容。

## skill 闭包是怎么定的

由上游声明推导，不写死清单：4 个插件的 \`AGENTS.md\`、\`agents/*.md\` frontmatter 里的 \`skills:\`，
加上各自的 \`plugin-sources.json\`。\`tools/skill-closure.py\` 每次同步时重新推导并输出清单。

## 相对上游的改动

插件代码、prompt、工作流与上游一致。改动都由 \`tools/apply_patches.py\` 套用，每个锚点必须恰好命中一次：

| 编号 | 文件 | 内容 |
|---|---|---|
| C1 | \`triton-op-generator/plugin-install.json\`、\`triton-auto-evolve/plugin-install.json\` | 知识库地址指向 \`$GREPO\` |
| C2 | \`tilelang2ascendc-ops-generator/init.sh\` | 默认知识库地址同上（\`CANNBOT_KNOWLEDGE_REPO_URL\` 仍可覆盖） |
| C4 | \`ascendc-ops-perf-evolution/init.sh\` | 知识安装脚本地址和默认知识库地址同上 |
| C5 | \`triton-auto-evolve/plugin-sources.json\` | 去掉两条上游已不存在的 skill 路径（上游修正后自动不再套用） |
| C8 | \`tilelang2ascendc-ops-generator/init.sh\` | 透传 \`CANNBOT_SKIP_KNOWLEDGE_RESOURCES\`，不设置时行为不变 |

此外 \`.gitmodules\` 的子模块地址由上游的 cannbot-skills 换成了 \`../CANNBot-skills.git\`。
EOF

# 4) 相对上游的改动
python3 -I "$HERE/apply_patches.py" "$TREE"

# 5) 提交；skills 以 gitlink 形式登记
. "$HERE/lib.sh"
git -C "$TREE" init -q -b master
git -C "$TREE" "${CANNBOT_IDENT[@]}" add -A
git -C "$TREE" update-index --add --cacheinfo 160000,"$SKILLS_COMMIT",vendor/cannbot-skills
git -C "$TREE" "${CANNBOT_IDENT[@]}" commit -q -m "Import cannbot@$CANNBOT_SHA with cannbot-skills@$SKILLS_SHA"
git clone -q --bare "$TREE" "$OUT"
continue_history "$OUT" "${PREVIOUS:-}" "Sync to cannbot@$CANNBOT_SHA with cannbot-skills@$SKILLS_SHA"
echo "built $OUT"
echo "  files: $(git -C "$OUT" ls-tree -r --name-only HEAD | wc -l) | submodule vendor/cannbot-skills @ $(git -C "$OUT" ls-tree HEAD vendor/cannbot-skills | awk '{print substr($3,1,10)}')"

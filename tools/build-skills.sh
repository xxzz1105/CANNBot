#!/usr/bin/env bash
# 从上游 cannbot-skills 的指定提交导出 skill 闭包，做成一个 bare 仓（分支 master）。
#   - 只用 git archive 导出 skill-paths.txt 里的路径（闭包由 skill-closure.py 推导），不整仓检出
#   - 目录层级与上游一致（ops/、community/ops/、infra/），插件的 plugin-sources.json 按这些路径引用
# 用法：
#   bash build-skills.sh <skills-sha> <out-bare-repo>
# 输出：一行 "SKILLS_COMMIT=<sha>"，供 build-main.sh 写入子模块 gitlink
# 环境变量：
#   SKILLS_REPO  来源仓（默认 refresh-upstream.sh 的输出目录）
#   PREVIOUS     上一版 skills 仓的地址；给了就把新提交接在它的 master 之上（见 lib.sh 的 continue_history）
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILLS_REPO="${SKILLS_REPO:-/tmp/cannbot-os-plan/upstream/cannbot-skills.git}"
SHA="${1:?usage: build-skills.sh <skills-sha> <out-bare-repo>}"
OUT="${2:?usage: build-skills.sh <skills-sha> <out-bare-repo>}"
[ -e "$OUT" ] && { echo "refusing to overwrite existing path: $OUT" >&2; exit 1; }
[ -s "$HERE/skill-paths.txt" ] || { echo "skill-paths.txt is missing or empty; run skill-closure.py first" >&2; exit 1; }

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cannbot-skills-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/tree"

git -C "$SKILLS_REPO" archive --format=tar "$SHA" -- $(tr '\n' ' ' < "$HERE/skill-paths.txt") LICENSE .gitattributes \
  | tar -x -C "$WORK/tree" --no-same-owner

SKILL_COUNT="$(wc -l < "$HERE/skill-paths.txt")"
cat > "$WORK/tree/README.md" <<EOF
# CANNBot-skills

本仓是 [cann/cannbot-skills](https://gitcode.com/cann/cannbot-skills) 的子集，只包含 GitHub 分发版
[CANNBot](https://github.com/xxzz1105/CANNBot) 里 4 个算子生成插件声明依赖的 ${SKILL_COUNT} 个 skill。
它作为子模块挂在主仓的 \`vendor/cannbot-skills\` 下，由插件安装器自动初始化，一般不需要单独克隆。

- 上游提交：\`cannbot-skills@${SHA}\`
- 目录层级与上游一致：\`ops/\`、\`community/ops/\`、\`infra/\`
- 除新增本文件外，没有修改任何上游文件；许可证见 [LICENSE](LICENSE)

需要哪些 skill 由上游插件的声明决定（frontmatter 的 \`skills:\` 和 \`plugin-sources.json\`），
主仓的 \`tools/skill-closure.py\` 每次同步时重新推导。上游开发、Issue 和 PR 仍在 GitCode。
EOF
printf '# 来源\n\n- 上游仓库：https://gitcode.com/cann/cannbot-skills\n- 上游提交：`cannbot-skills@%s`\n- 导出路径：主仓 `tools/skill-paths.txt` 中的 %s 个路径，外加 `LICENSE` 和 `.gitattributes`\n- 导出方式：`git archive`，未做整仓检出，未修改上游文件\n' "$SHA" "$SKILL_COUNT" > "$WORK/tree/PROVENANCE.md"

. "$HERE/lib.sh"
git -C "$WORK/tree" init -q -b master
git -C "$WORK/tree" "${CANNBOT_IDENT[@]}" add -A
git -C "$WORK/tree" "${CANNBOT_IDENT[@]}" commit -q -m "Import cannbot-skills@$SHA (skill closure of the 4 operator-generation plugins)"
git clone -q --bare "$WORK/tree" "$OUT"
continue_history "$OUT" "${PREVIOUS:-}" "Sync to cannbot-skills@$SHA (skill closure of the 4 operator-generation plugins)"
echo "built $OUT"
echo "  files: $(git -C "$OUT" ls-tree -r --name-only HEAD | wc -l) | skills: $SKILL_COUNT"
echo "SKILLS_COMMIT=$(git -C "$OUT" rev-parse HEAD)"

#!/usr/bin/env bash
# 从指定的上游提交导出知识仓的裁剪版（方案里的 K-trim），做成一个本地 bare 仓（分支 master）。
#   - 只用 git archive 导出（不整仓检出，不改动来源仓库）
#   - 排除：knowledge/model 各子域、knowledge/ops 下 {catlass,catlass-dsl,cannbotdsl,pypto} 的卡片、
#           evals、logs、.gitcode；被排除域的 index.md 占位保留，避免上游文档里的链接悬空
#   - 上游文件一律不改；裁剪说明写在新文件 TRIMMED.md
# 用法：
#   bash build-knowledge.sh <knowledge-sha> <out-bare-repo> [--no-index-check]
# 环境变量：
#   KNOWLEDGE_REPO  来源仓（默认 refresh-upstream.sh 的缓存目录）
#   PREVIOUS        上一版知识仓的地址；给了就把新提交接在它的 master 之上（见 lib.sh 的 continue_history）
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
KNOWLEDGE_REPO="${KNOWLEDGE_REPO:-$HOME/.cache/cannbot-upstream/cannbot-knowledge.git}"
SHA="${1:?usage: build-knowledge.sh <knowledge-sha> <out-bare-repo> [--no-index-check]}"
OUT="${2:?usage: build-knowledge.sh <knowledge-sha> <out-bare-repo> [--no-index-check]}"
INDEX_CHECK=1
[ "${3:-}" = "--no-index-check" ] && INDEX_CHECK=0

[ -e "$OUT" ] && { echo "refusing to overwrite existing path: $OUT" >&2; exit 1; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/cannbot-knowledge-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# 1) 排除清单：被裁剪域下除 index.md 以外的全部子项
EXCLUDE=()
for domain in knowledge/model knowledge/ops/catlass knowledge/ops/catlass-dsl knowledge/ops/cannbotdsl knowledge/ops/pypto; do
  while read -r child; do
    [ -n "$child" ] && EXCLUDE+=(":(exclude)$domain/$child")
  done < <(git -C "$KNOWLEDGE_REPO" ls-tree --name-only "$SHA" "$domain/" | sed "s#^$domain/##" | grep -v '^index\.md$' || true)
done
EXCLUDE+=(":(exclude)evals" ":(exclude)logs" ":(exclude).gitcode")

# 2) 导出
mkdir -p "$WORK/tree"
git -C "$KNOWLEDGE_REPO" archive --format=tar "$SHA" -- . "${EXCLUDE[@]}" | tar -x -C "$WORK/tree" --no-same-owner
cat > "$WORK/tree/TRIMMED.md" <<EOF
# 裁剪说明

本仓是 \`cann/cannbot-knowledge\` 的裁剪版，只保留算子生成插件（Ascend C / TileLang / Triton）
用得到的内容。上游提交：\`$SHA\`。

未包含：\`knowledge/model\` 各子域、\`knowledge/ops/{catlass,catlass-dsl,cannbotdsl,pypto}\` 的卡片、
\`evals\`、\`logs\`、\`.gitcode\`。被裁剪域的 \`index.md\` 保留为占位，因此上游文档里的链接不会悬空。
除新增本文件外，没有修改任何上游文件。
EOF

# 3) 提交为 master，再转成 bare 仓
. "$HERE/lib.sh"
git -C "$WORK/tree" init -q -b master
git -C "$WORK/tree" "${CANNBOT_IDENT[@]}" add -A
git -C "$WORK/tree" "${CANNBOT_IDENT[@]}" commit -q -m "Import cannbot-knowledge@$SHA (ops-related subset)"
git clone -q --bare "$WORK/tree" "$OUT"
continue_history "$OUT" "${PREVIOUS:-}" "Sync to cannbot-knowledge@$SHA (ops-related subset)"
echo "built $OUT"
echo "  files: $(find "$WORK/tree" -path "$WORK/tree/.git" -prune -o -type f -print | wc -l), bytes: $(find "$WORK/tree" -path "$WORK/tree/.git" -prune -o -type f -printf '%s\n' | awk '{s+=$1} END {print s}')"
echo "  knowledge/:"; for d in "$WORK/tree"/knowledge/*; do printf "    %-12s %5d files\n" "$(basename "$d")" "$(find "$d" -type f | wc -l)"; done
for gone in knowledge/model/inference knowledge/ops/catlass-dsl/apis evals logs .gitcode; do
  [ -e "$WORK/tree/$gone" ] && { echo "  UNEXPECTED: $gone still present" >&2; exit 1; }
done

# 4) 在这个仓的一份真实克隆上构建并校验检索索引（上游自带工具）
if [ "$INDEX_CHECK" -eq 1 ]; then
  git clone -q "$OUT" "$WORK/check"
  TOOL="$WORK/check/.agents/skills/knowledge-query/scripts/knowledge_index.py"
  ROOT="$WORK/check"
  if python3 "$TOOL" --knowledge-root "$ROOT" build; then echo "  index build: OK"; else echo "  index build: FAILED"; exit 1; fi
  if python3 "$TOOL" --knowledge-root "$ROOT" verify --level full; then echo "  index verify (full): OK"; else echo "  index verify (full): FAILED"; exit 1; fi
  echo "  index size: $(du -h "$ROOT/artifacts/indexes/"* 2>/dev/null | awk '{print $1}' | tr '\n' ' ')"
fi

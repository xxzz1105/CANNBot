#!/usr/bin/env bash
# 一条命令构建三个分发仓到输出目录，目录名与 GitHub 仓库名一致：
#   CANNBot.git（主仓）  CANNBot-skills.git（skills 子仓）  CANNBot-knowledge.git（知识仓）
# 构建顺序有依赖：先推导 skill 闭包 → 建 skills 仓 → 建知识仓 → 用 skills 仓的提交号建主仓。
#
# 用法：
#   bash build-all.sh <out-dir> [cannbot-sha skills-sha knowledge-sha]
#   不给提交号时，取 refresh-upstream.sh 抓到的三个 master 尖端。
#
# 历史是线性的：新提交接在上一版的 master 之上，用户 git pull 可以快进。上一版从哪里取，按顺序：
#   1) PREVIOUS_BASE 指定的目录（<PREVIOUS_BASE>/CANNBot*.git），用于正式发布，指向已发布的仓名前缀
#   2) 输出目录里已有的同名仓（重新构建时）
#   3) 都没有 → 首次发布，生成根提交
#
# 环境变量：
#   UPSTREAM_DIR        三个上游仓所在的目录（默认 refresh-upstream.sh 使用的缓存目录）
#   PREVIOUS_BASE       上一版三个仓所在的目录或 URL 前缀
#   KNOWLEDGE_REPO_URL  写进插件的知识库地址（默认 GitHub 地址；本地演练可指向 file://）
#   SKIP_INDEX_CHECK=1  跳过知识仓的索引构建校验
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UP="${UPSTREAM_DIR:-$HOME/.cache/cannbot-upstream}"
OUT="${1:?usage: build-all.sh <out-dir> [cannbot-sha skills-sha knowledge-sha]}"
mkdir -p "$OUT"
tip() { git -C "$UP/$1.git" rev-parse --verify "$2"; }
CANNBOT_SHA="${2:-$(tip cannbot refs/remotes/upstream/master)}"
SKILLS_SHA="${3:-$(tip cannbot-skills refs/remotes/upstream/master)}"
KNOWLEDGE_SHA="${4:-$(tip cannbot-knowledge refs/remotes/upstream/master)}"
export KNOWLEDGE_REPO_URL="${KNOWLEDGE_REPO_URL:-https://github.com/xxzz1105/CANNBot-knowledge.git}"
INDEX_FLAG=(); [ "${SKIP_INDEX_CHECK:-0}" = 1 ] && INDEX_FLAG=(--no-index-check)

# previous(): 打印上一版仓的地址，并把输出目录里的旧仓挪开；没有旧仓则打印空串
previous() {
  local name="$1"
  if [ -n "${PREVIOUS_BASE:-}" ]; then
    rm -rf "$OUT/$name.git"
    echo "${PREVIOUS_BASE%/}/$name.git"
  elif [ -e "$OUT/$name.git" ]; then
    rm -rf "$OUT/.previous-$name.git"
    mv "$OUT/$name.git" "$OUT/.previous-$name.git"
    echo "file://$OUT/.previous-$name.git"
  fi
}

echo "[1/4] skill closure"
python3 -I "$HERE/skill-closure.py" "$UP/cannbot.git" "$CANNBOT_SHA" "$UP/cannbot-skills.git" "$SKILLS_SHA" \
  --paths-out "$HERE/skill-paths.txt" > "$OUT/skill-closure.md"
grep -E '^(TOTAL|UNRESOLVED)' "$OUT/skill-closure.md" | sed 's/^/      /'
[ -s "$HERE/skill-paths.txt" ] || { echo "skill closure is empty" >&2; exit 1; }

echo "[2/4] skills repository"
SKILLS_COMMIT="$(PREVIOUS="$(previous CANNBot-skills)" bash "$HERE/build-skills.sh" "$SKILLS_SHA" "$OUT/CANNBot-skills.git" \
  | tee /dev/stderr | sed -n 's/^SKILLS_COMMIT=//p')"
[ -n "$SKILLS_COMMIT" ] || { echo "build-skills.sh did not report SKILLS_COMMIT" >&2; exit 1; }

echo "[3/4] knowledge repository"
PREVIOUS="$(previous CANNBot-knowledge)" bash "$HERE/build-knowledge.sh" "$KNOWLEDGE_SHA" "$OUT/CANNBot-knowledge.git" "${INDEX_FLAG[@]}"

echo "[4/4] main repository"
PREVIOUS="$(previous CANNBot)" SKILLS_COMMIT="$SKILLS_COMMIT" \
  bash "$HERE/build-main.sh" "$CANNBOT_SHA" "$SKILLS_SHA" "$OUT/CANNBot.git"

rm -rf "$OUT"/.previous-*.git
echo "done: $OUT"
echo "  cannbot@${CANNBOT_SHA:0:10}  skills@${SKILLS_SHA:0:10}  knowledge@${KNOWLEDGE_SHA:0:10}"
echo "  knowledge URL written into plugins: $KNOWLEDGE_REPO_URL"

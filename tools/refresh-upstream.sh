#!/usr/bin/env bash
# 刷新三个上游仓（cann/cannbot、cannbot-skills、cannbot-knowledge）的 master：
#   - 只下载本地 bare mirror 里没有的新对象（mirror 作为 alternates 对象库，并作为协商基线）
#   - 不改动 github_test/mirrors，不做整仓检出，不碰 refs/keep-around、merge-requests 等
#   - 本脚本不改任何代理/TLS 设置，走什么网络配置由调用方的 git 配置决定
#
# 用法：
#   bash refresh-upstream.sh            联网刷新，并汇总与上次基线的差异
#   bash refresh-upstream.sh --check    只做离线自检（不联网）
# 环境变量：
#   MIRRORS  本地 bare mirror 目录（{cannbot,cannbot-skills,cannbot-knowledge}.git），默认 $HOME/cannbot-mirrors
#   DEST     存放新对象的目录，默认 /tmp/cannbot-os-plan/upstream
#   UPSTREAM_BASE 上游 URL 前缀，默认 https://gitcode.com/cann（离线演练时可指向本地 mirror 的 file:// 地址）
set -euo pipefail

MIRRORS="${MIRRORS:-$HOME/cannbot-mirrors}"
DEST="${DEST:-/tmp/cannbot-os-plan/upstream}"
UPSTREAM_BASE="${UPSTREAM_BASE:-https://gitcode.com/cann}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

# 上次分析基线（cannbot-skills 取 cannbot@f18aadc43 钉住的 gitlink）
base_of() {   # 上次发布时的提交；可用环境变量 BASE_CANNBOT / BASE_SKILLS / BASE_KNOWLEDGE 覆盖
  local v
  case "$1" in
    cannbot)           v="${BASE_CANNBOT:-f18aadc43}" ;;
    cannbot-skills)    v="${BASE_SKILLS:-fd4c2b185bcadd8e576d0f1ec6d06c11cc9d91b6}" ;;
    cannbot-knowledge) v="${BASE_KNOWLEDGE:-9962d5517}" ;;
  esac
  echo "$v"
}

# 各仓里与本方案相关的路径
PATHS_MAIN="plugins-community/tilelang2ascendc-ops-generator plugins-community/ascendc-ops-perf-evolution plugins-community/triton-auto-evolve plugins-official/triton-op-generator plugins-official/LICENSE plugins-official/README.md script/bin script/lib script/package.json script/index.js script/LICENSE script/README.md LICENSE .gitmodules .gitattributes .gitignore"
PATHS_SKILLS="$(tr '\n' ' ' < "$HERE/skill-paths.txt") LICENSE"
paths_of() {
  case "$1" in
    cannbot)        echo "$PATHS_MAIN" ;;
    cannbot-skills) echo "$PATHS_SKILLS" ;;
  esac
}

for r in cannbot cannbot-skills cannbot-knowledge; do
  src="$MIRRORS/$r.git"
  [ -d "$src/objects" ] || { echo "mirror not found: $src" >&2; exit 1; }
  d="$DEST/$r.git"
  [ -d "$d/objects" ] || git init -q --bare "$d"

  # 1) mirror 的对象库作为 alternates；mirror 的各个分支尖端作为协商基线（只传增量）
  echo "$src/objects" > "$d/objects/info/alternates"
  while read -r ref; do [ -n "$ref" ] && git -C "$d" update-ref -d "$ref"; done < <(git -C "$d" for-each-ref --format='%(refname)' refs/known)
  n=0
  for sha in $(git -C "$src" for-each-ref --format='%(objectname)' refs/heads refs/gitcode refs/github | sort -u); do
    git -C "$d" update-ref "refs/known/$n" "$sha"; n=$((n + 1))
  done
  base="$(base_of "$r")"
  git -C "$d" cat-file -e "$base^{commit}" || { echo "[$r] baseline $base missing in mirror" >&2; exit 1; }

  # 2) 只取 master
  if [ "$CHECK_ONLY" -eq 0 ]; then
    GIT_TERMINAL_PROMPT=0 git -C "$d" fetch --no-tags "$UPSTREAM_BASE/$r.git" "+refs/heads/master:refs/remotes/upstream/master"
  fi

  # 3) 汇总
  tip="$(git -C "$d" rev-parse --verify -q refs/remotes/upstream/master || true)"
  echo "[$r] mirror tips: $n | baseline: $(git -C "$d" log -1 --format='%h %ci' "$base")"
  if [ -z "$tip" ]; then
    echo "      upstream/master: not fetched yet"
    continue
  fi
  echo "      upstream/master: $(git -C "$d" log -1 --format='%h %ci %s' "$tip")"
  echo "      new commits on master since baseline: $(git -C "$d" rev-list --count "$base..$tip")"
  if [ "$r" = cannbot-knowledge ]; then
    echo "      changed (top-level dirs):"
    git -C "$d" diff --name-only "$base" "$tip" | awk -F/ '{print $1}' | sort | uniq -c | sed 's/^/        /'
  else
    echo "      changed files in scope:"
    git -C "$d" diff --stat "$base" "$tip" -- $(paths_of "$r") | tail -n 40 | sed 's/^/        /'
  fi
done

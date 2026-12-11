#!/usr/bin/env bash
# 刷新三个上游仓（cann/cannbot、cannbot-skills、cannbot-knowledge）的 master 尖端，供 build-all.sh 使用。
#   - 每个仓在 DEST 下保存一个浅克隆的 bare 仓：只有 master 的最新提交，不拉整仓历史；首次运行自动创建
#   - 之后每次运行只取 master 的新增内容；不改动任何上游仓库
#   - 刷新后汇总"与基线相比、落在方案范围内的文件差异"
#       基线默认是上一次刷新看到的尖端（保存在 refs/baselines/previous），
#       也可以用 BASE_CANNBOT / BASE_SKILLS / BASE_KNOWLEDGE 指定为上次发布对应的提交号
#       （浅克隆里没有这个提交时，脚本会按提交号向上游再取一次；取不到就跳过汇总）
# 用法：
#   bash refresh-upstream.sh            刷新并汇总
#   bash refresh-upstream.sh --check    只做离线自检（不联网）
# 环境变量：
#   DEST               存放三个 bare 仓的目录，默认 $HOME/.cache/cannbot-upstream
#   UPSTREAM_BASE      上游 URL 前缀，默认 https://gitcode.com/cann
#   BASE_CANNBOT、BASE_SKILLS、BASE_KNOWLEDGE   对比基线的提交号
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${DEST:-$HOME/.cache/cannbot-upstream}"
UPSTREAM_BASE="${UPSTREAM_BASE:-https://gitcode.com/cann}"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

# 各仓里与本方案相关的路径（差异汇总只看这些）
PATHS_MAIN="plugins-community/tilelang2ascendc-ops-generator plugins-community/ascendc-ops-perf-evolution plugins-community/triton-auto-evolve plugins-official/triton-op-generator plugins-official/LICENSE script/bin script/lib script/package.json script/index.js script/LICENSE script/README.md LICENSE .gitmodules .gitattributes .gitignore"
PATHS_SKILLS="$(tr '\n' ' ' < "$HERE/skill-paths.txt") LICENSE"
paths_of() {
  case "$1" in
    cannbot)        echo "$PATHS_MAIN" ;;
    cannbot-skills) echo "$PATHS_SKILLS" ;;
  esac
}
base_env() {
  case "$1" in
    cannbot)          echo "BASE_CANNBOT" ;;
    cannbot-skills)   echo "BASE_SKILLS" ;;
    cannbot-knowledge) echo "BASE_KNOWLEDGE" ;;
  esac
}

mkdir -p "$DEST"
for r in cannbot cannbot-skills cannbot-knowledge; do
  d="$DEST/$r.git"
  ref="refs/remotes/upstream/master"
  prev="refs/baselines/previous"

  if [ ! -d "$d/objects" ]; then
    git init -q --bare "$d"
    git -C "$d" remote add origin "$UPSTREAM_BASE/$r.git"
    git -C "$d" config remote.origin.fetch "+refs/heads/master:$ref"
  fi

  old="$(git -C "$d" rev-parse --verify -q "$ref" || true)"
  if [ "$CHECK_ONLY" -eq 0 ]; then
    GIT_TERMINAL_PROMPT=0 git -C "$d" fetch -q --depth 1 --no-tags origin "+refs/heads/master:$ref"
    tip="$(git -C "$d" rev-parse "$ref")"
  else
    tip="$old"
  fi

  echo "[$r] $d"
  if [ -z "$tip" ]; then echo "      master: not fetched yet"; continue; fi
  echo "      master: $(git -C "$d" log -1 --format='%h %ci %s' "$tip")"

  env_name="$(base_env "$r")"
  base="${!env_name:-}"
  if [ -z "$base" ]; then
    base="$(git -C "$d" rev-parse --verify -q "$prev" || true)"
    [ -n "$base" ] && base_note="上次刷新看到的尖端"
  else
    base_note="指定的基线"
  fi
  if [ "$CHECK_ONLY" -eq 0 ]; then
    if [ -z "$base" ]; then
      echo "      baseline: none (first refresh; no diff summary)"
    elif [ "$base" = "$tip" ]; then
      echo "      baseline ($base_note): same as master, nothing new"
    else
      if ! git -C "$d" cat-file -e "$base^{commit}" 2>/dev/null && [ "$CHECK_ONLY" -eq 0 ]; then
        GIT_TERMINAL_PROMPT=0 git -C "$d" fetch -q --depth 1 --no-tags origin "$base" 2>/dev/null || true
      fi
      if git -C "$d" cat-file -e "$base^{commit}" 2>/dev/null; then
        echo "      baseline ($base_note): $(git -C "$d" log -1 --format='%h %ci' "$base")"
        if [ "$r" = cannbot-knowledge ]; then
          echo "      changed files by top-level directory:"
          git -C "$d" diff --name-only "$base" "$tip" | awk -F/ '{print $1}' | sort | uniq -c | sed 's/^/        /'
        else
          echo "      changed files in scope:"
          git -C "$d" diff --stat "$base" "$tip" -- $(paths_of "$r") | tail -n 40 | sed 's/^/        /'
        fi
      else
        echo "      baseline ($base_note ${base:0:10}) is not available locally; diff summary skipped"
      fi
    fi
    git -C "$d" update-ref "$prev" "$tip"
  fi
done

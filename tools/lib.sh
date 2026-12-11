#!/usr/bin/env bash
# 构建脚本共用的函数（被 source，不单独执行）。

CANNBOT_IDENT=(-c user.name="cannbot-sync" -c user.email="cannbot-sync@local")

# continue_history <git-dir> <previous-url> <message>
# 把 <git-dir> 的 master 重新挂到 <previous-url> 的 master 尖端之上（保留新导出的树），
# 这样上一版的克隆可以用 git pull 快进。首次发布（<previous-url> 为空或没有 master）时不做任何事。
continue_history() {
  local repo="$1" previous="$2" message="$3" prev new
  [ -n "$previous" ] || { echo "  history: new root commit (no previous release)"; return 0; }
  if ! git -C "$repo" fetch -q --depth 1 "$previous" master 2>/dev/null; then
    echo "  history: new root commit ($previous has no reachable master branch)"
    return 0
  fi
  prev="$(git -C "$repo" rev-parse FETCH_HEAD)"
  new="$(git -C "$repo" "${CANNBOT_IDENT[@]}" commit-tree 'HEAD^{tree}' -p "$prev" -m "$message")"
  git -C "$repo" update-ref refs/heads/master "$new"
  git -C "$repo" update-ref -d FETCH_HEAD 2>/dev/null || true
  echo "  history: continues $(git -C "$repo" rev-parse --short "$prev") from $previous"
}

# refuse_existing <path>
refuse_existing() { [ ! -e "$1" ] || { echo "refusing to overwrite existing path: $1" >&2; exit 1; }; }

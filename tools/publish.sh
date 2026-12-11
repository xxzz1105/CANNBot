#!/usr/bin/env bash
# 把 build-all.sh 的输出推送到 GitHub：三个仓各推 master，顺序是 skills、知识仓、最后主仓
#（主仓的 gitlink 指向 skills 仓的提交，skills 先到，别人才克隆得到）。
# 凭证只从环境变量 GH_TOKEN 读取，通过 credential helper 交给 git：不进 URL，不进 remote 配置，不落盘。
# 远端 master 不是本地 master 的祖先时拒绝推送（避免覆盖已发布的历史）。
# 本脚本不创建仓库：三个仓需要先在 GitHub 上建好（空的私有仓即可，不要带 README 或 .gitignore 初始化）。
# 用法：
#   GH_TOKEN=<PAT> bash publish.sh <out-dir> [base-url]
#   base-url 默认 https://github.com/xxzz1105
#   FORCE=1  确认要覆盖远端历史时使用
set -euo pipefail

OUT="${1:?usage: GH_TOKEN=<PAT> bash publish.sh <out-dir> [base-url]}"
BASE="${2:-https://github.com/xxzz1105}"
export GH_TOKEN
[ -n "${GH_TOKEN:-}" ] || { echo "GH_TOKEN is not set" >&2; exit 1; }
HELPER='!f() { test "$1" = get && printf "username=x-access-token\npassword=%s\n" "$GH_TOKEN"; }; f'
gitx() { GIT_TERMINAL_PROMPT=0 git -c "credential.helper=$HELPER" "$@"; }

for name in CANNBot-skills CANNBot-knowledge CANNBot; do
  repo="$OUT/$name.git"
  [ -d "$repo" ] || { echo "missing: $repo (run build-all.sh first)" >&2; exit 1; }
  url="$BASE/$name.git"
  remote_tip="$(gitx ls-remote --exit-code "$url" refs/heads/master 2>/dev/null | cut -f1 || true)"
  if [ -n "$remote_tip" ] && ! git -C "$repo" merge-base --is-ancestor "$remote_tip" master 2>/dev/null; then
    if [ "${FORCE:-0}" = 1 ]; then
      echo "$name: remote master ${remote_tip:0:10} is not an ancestor of local master $(git -C "$repo" rev-parse --short master); forcing"
    else
      echo "refusing to push $name: remote master ${remote_tip:0:10} is not an ancestor of local master $(git -C "$repo" rev-parse --short master)." >&2
      echo "Rebuild on top of the published history (PREVIOUS_BASE=$BASE bash tools/build-all.sh ...) or set FORCE=1." >&2
      exit 1
    fi
  fi
  gitx -C "$repo" push "$url" "+refs/heads/master:refs/heads/master"
  echo "pushed $name -> $url ($(git -C "$repo" rev-parse --short master))"
done

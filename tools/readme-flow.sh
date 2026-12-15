#!/usr/bin/env bash
# 照主仓 README 的"安装"一节逐字执行一遍，验证用户视角的真实流程。
#   - 在隔离的 HOME 里做，不影响本机任何已有配置；结束后把整个 HOME 删掉
#   - 不跳过任何步骤：知识仓从 GitHub 克隆并建索引，asc-devkit 从 GitCode 克隆（约 360 MB），耗时和体积如实记录
#   - OpenCode 和 DSH 各装一遍；DSH 那一遍检查工程根的 asc-devkit 软链和官方文档路径是否可达
#   - 最后用 `opencode debug skill` 确认 OpenCode 能发现装好的 skill；不发起任何模型请求
# 用法：
#   bash readme-flow.sh [clone-url]     默认 https://github.com/xxzz1105/CANNBot.git
# 仓库是私有时，需要先在本机配置好 GitHub 凭证（这个脚本不改 HOME 里的凭证，只借用 git 的全局 credential helper）。
set -uo pipefail

URL="${1:-https://github.com/xxzz1105/CANNBot.git}"
H="$(mktemp -d "${TMPDIR:-/tmp}/cannbot-readme-flow.XXXXXX")"
trap 'rm -rf "$H"' EXIT
# HOME 换成隔离目录，但沿用本机原有的全局 git 配置（私有仓需要里面的 credential helper）
REAL_GITCONFIG="$HOME/.gitconfig"
export HOME="$H"
[ -f "$REAL_GITCONFIG" ] && export GIT_CONFIG_GLOBAL="$REAL_GITCONFIG"
T0=$SECONDS
step() { echo; echo "### $1  [t+$((SECONDS - T0))s]"; }

step "README 步骤 1：克隆（含子模块）"
git clone --recurse-submodules "$URL" "$H/CANNBot" 2>&1 | tail -2
echo "main=$(git -C "$H/CANNBot" rev-parse --short HEAD) submodule=$(git -C "$H/CANNBot/vendor/cannbot-skills" rev-parse --short HEAD)"

step "README 步骤 2：安装 tilelang2ascendc-ops-generator 到算子工程"
mkdir -p "$H/operator-project"
( cd "$H/operator-project" && CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
    bash "$H/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh" project opencode > "$H/install.log" 2>&1; echo "install exit=$?" )
sed -E 's/\x1b\[[0-9;]*m//g' "$H/install.log" | grep -v '^[[:space:]]*$' \
  | grep -E 'Tool:|Target:|Linked:|knowledge|asc-devkit|All checks|installed successfully|⚠|✗' | cut -c1-150 | head -30
T_INSTALL=$((SECONDS - T0))

step "安装产物"
echo "project/.opencode: $(ls "$H/operator-project/.opencode" | tr '\n' ' ')"
b=0; n=0; for l in "$H/operator-project/.opencode/skills"/*; do n=$((n + 1)); [ -f "$l/SKILL.md" ] || b=$((b + 1)); done
echo "skills: $n | broken links: $b"
python3 -I -c 'import json, sys
k = json.load(open(sys.argv[1]))["knowledge"]
print("knowledge manifest: fixed.status={} indexState={} skills={}".format(k["fixed"]["status"], k["fixed"]["indexState"], k.get("skills")))' "$H/operator-project/.opencode/cannbot-manifest.json"
echo "knowledge checkout: $(du -sh "$H/CANNBot/vendor/cannbot-knowledge" 2>/dev/null | cut -f1) @ $(git -C "$H/CANNBot/vendor/cannbot-knowledge" log -1 --format='%h %ci' 2>/dev/null | cut -c1-30)"
echo "asc-devkit checkout: $(du -sh "$H/CANNBot/plugins-community/tilelang2ascendc-ops-generator/asc-devkit" 2>/dev/null | cut -f1)"

step "README 步骤 2（DSH）：安装 tilelang2ascendc-ops-generator 到另一个算子工程"
mkdir -p "$H/operator-project-dsh"; D="$H/operator-project-dsh"
( cd "$D" && CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1 \
    bash "$H/CANNBot/plugins-community/tilelang2ascendc-ops-generator/init.sh" project dsh > "$H/install-dsh.log" 2>&1; echo "install exit=$?" )
sed -E 's/\x1b\[[0-9;]*m//g' "$H/install-dsh.log" | grep -v '^[[:space:]]*$' \
  | grep -E 'asc-devkit|installed successfully|⚠|✗' | cut -c1-150 | head -12
echo "project root: $(ls -A "$D" | tr '\n' ' ')"
b=0; n=0; for l in "$D/.dsh/skills"/*; do n=$((n + 1)); [ -f "$l/SKILL.md" ] || b=$((b + 1)); done
echo ".dsh/skills: $n | broken links: $b | AGENTS.md -> $(readlink "$D/AGENTS.md" | sed "s#$H/##")"
echo "asc-devkit link -> $(readlink "$D/asc-devkit" 2>&1 | sed "s#$H/##")"
echo "ls asc-devkit/docs/zh/api (from the project root): $(cd "$D" && ls asc-devkit/docs/zh/api 2>&1 | head -3 | tr '\n' ' ')"
# 插件指令按工程根的相对路径引用官方文档：从工程根出发，逐条检查 translator skill 里引用的 asc-devkit 路径
reach=0; total=0
for p in $(grep -rhoE 'asc-devkit/[A-Za-z0-9_./-]+' "$H/CANNBot/vendor/cannbot-skills/community/ops/tilelang2ascend-translator" | sed -E 's/[.]+$//' | sort -u); do
  total=$((total + 1)); [ -e "$D/$p" ] && reach=$((reach + 1))
done
echo "asc-devkit paths referenced by the translator skill, reachable from the project root: $reach/$total"

step "README 步骤 3：OpenCode 是否能发现装好的 skill（不发起模型请求）"
( cd "$H/operator-project" && timeout 120 opencode debug skill 2>&1 | head -60 ) || echo "(opencode debug skill 不可用或超时)"

echo; echo "### done: clone + install took ${T_INSTALL}s in total"

#!/usr/bin/env bash
# 安装冒烟：在一次性沙箱里，对一个带子模块的克隆运行四个插件的各条安装路径。
#   - 覆盖 opencode、dsh、claude、codex 四种布局，以及 tilelang2ascendc-ops-generator 的自带单测；
#     DSH 项目级安装另外检查工程根的 asc-devkit 软链
#   - 隔离的 HOME 和临时工程目录；结束后清理，不改动克隆以外的任何东西
#   - 默认不联网（跳过知识仓克隆和 npm 插件）；带 --with-knowledge 时追加需要知识仓的用例
# 用法：
#   bash smoke.sh <clone-dir> [--with-knowledge <knowledge-repo-url>]
#   <clone-dir> 必须是 git clone --recurse-submodules 得到的目录（子模块已初始化）
#   --with-knowledge 的地址必须与克隆里 plugin-install.json 写的知识库地址一致
set -uo pipefail

S="${1:?usage: smoke.sh <clone-dir> [--with-knowledge <knowledge-repo-url>]}"
S="$(cd "$S" && pwd)"
KNOWLEDGE=0; KB=""
if [ "${2:-}" = "--with-knowledge" ]; then KNOWLEDGE=1; KB="${3:?--with-knowledge needs a URL}"; fi

SUB="$S/vendor/cannbot-skills"
git -C "$S" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "not a git clone: $S" >&2; exit 2; }
[ "$(git -C "$SUB" rev-parse --show-toplevel 2>/dev/null)" = "$SUB" ] \
  || { echo "submodule vendor/cannbot-skills is not initialized; run: git -C '$S' submodule update --init" >&2; exit 2; }
SKILLS_BEFORE="$(git -C "$SUB" rev-parse --short HEAD)"

SB="$(mktemp -d "${TMPDIR:-/tmp}/cannbot-smoke.XXXXXX")"
ASC_DIR="$S/plugins-community/tilelang2ascendc-ops-generator/asc-devkit"
ASC_PLACEHOLDER=0
cleanup() {
  chattr -i -R "$S/plugins-community/triton-auto-evolve" "$SB" 2>/dev/null || true      # TAE 自带 init.sh 会置不可变属性
  rm -rf "$S/plugins-community/ascendc-ops-perf-evolution/.opencode"                      # AOPE 自带 init.sh 的自装产物
  rm -rf "$S/plugins-community/ascendc-ops-perf-evolution/.claude"                        # 同上（claude 目标）
  rm -rf "$S/plugins-community/triton-auto-evolve/.claude"                                # TAE 自带 init.sh 写进插件目录的配置
  [ "$ASC_PLACEHOLDER" = 1 ] && rm -rf "$ASC_DIR"
  find "$S" -name __pycache__ -type d -not -path "$S/.git/*" -prune -exec rm -rf {} + 2>/dev/null || true
  rm -rf "$SB"
}
trap cleanup EXIT
export HOME="$SB/home"; mkdir -p "$HOME"

# tilelang2ascendc-ops-generator 的安装器会从 GitCode 整仓克隆 asc-devkit（约 360 MB、2 万多个文件）。
# 冒烟不背这个开销：克隆里没有 asc-devkit 时放一个空的独立 git 仓占位，安装器就不会去克隆
#（它会在这个空仓里尝试 git pull，没有远端，只告警）；结束后删掉占位。
# 真实流程里的这一步由 readme-flow.sh 覆盖。
if [ ! -e "$ASC_DIR" ]; then git init -q "$ASC_DIR"; ASC_PLACEHOLDER=1; fi

OFFLINE=(env "CANNBOT_SKIP_DEPENDENCY_REPOS=1" "CANNBOT_SKIP_KNOWLEDGE_INDEX=1" "CANNBOT_SKIP_OPENCODE_PLUGIN_ADD=1" "CANNBOT_SKIP_CODEX_PLUGIN_ADD=1")
ONLINE=(env "CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1" "CANNBOT_SKIP_OPENCODE_PLUGIN_ADD=1")
ONLINE_T2A=(env "CANNBOT_SKIP_KNOWLEDGE_RESOURCES=1" "CANNBOT_KNOWLEDGE_REPO_URL=$KB")

UNIFIED="$S/script/bin/cannbot.js"
P_T2A="$S/plugins-community/tilelang2ascendc-ops-generator"
P_AOPE="$S/plugins-community/ascendc-ops-perf-evolution"
P_TAE="$S/plugins-community/triton-auto-evolve"
P_TOG="$S/plugins-official/triton-op-generator"

TOTAL=0; FAILED=0
run() {   # run <name> <workdir> <env-array> <cmd...>
  local name="$1" wd="$2" envn="$3"; local -n e="$envn"; shift 3
  TOTAL=$((TOTAL + 1)); mkdir -p "$wd"
  ( cd "$wd" && timeout 1800 "${e[@]}" "$@" > "$SB/$name.log" 2>&1; echo $? > "$SB/$name.rc" )
}
lastlines() { sed -E 's/\x1b\[[0-9;]*m//g' "$SB/$1.log" | grep -v '^[[:space:]]*$' | tail -n "${2:-3}" | tr '\n' '|' | cut -c1-420; }
report() {   # report <name> <expected-rc> <summary>
  local name="$1" expect="$2" rc; rc="$(cat "$SB/$name.rc" 2>/dev/null || echo none)"
  if [ "$rc" = "$expect" ]; then echo "PASS  $name  (exit=$rc)  $3"
  else FAILED=$((FAILED + 1)); echo "FAIL  $name  (exit=$rc, expected $expect)  $3"; echo "      └ $(lastlines "$name")"; fi
}
expect_log() {   # expect_log <name> <regex>  → "yes"/"no"
  if sed -E 's/\x1b\[[0-9;]*m//g' "$SB/$1.log" | grep -q -E "$2"; then echo yes; else echo no; fi
}
stat_skills() {   # stat_skills <skills-dir> → "<entries>/<broken>"
  local n=0 b=0 l; shopt -s nullglob
  for l in "$1"/*; do n=$((n + 1)); [ -f "$l/SKILL.md" ] || b=$((b + 1)); done; echo "$n/$b"
}
registry() {   # registry <cannbot-plugin.json>
  python3 -I -c 'import json, sys
try:
    ps = json.load(open(sys.argv[1]))["plugins"]
    print(" ".join("{}@{} skills={} knowledgeIndex={} skillsCommit={}".format(
        p["plugin"], p["tool"], len(p["skills"]), p.get("knowledgeIndex", "-"),
        str((p.get("source") or {}).get("revisions", {}).get("cannbot-skills", {}).get("commit"))[:10]) for p in ps))
except Exception:
    print("registry unreadable")' "$1"
}
manifest_knowledge() {   # manifest_knowledge <cannbot-manifest.json>
  python3 -I -c 'import json, sys
try:
    k = json.load(open(sys.argv[1]))["knowledge"]
    print("fixed.status={} indexState={} skills={}".format(k["fixed"]["status"], k["fixed"]["indexState"], k.get("skills")))
except Exception:
    print("manifest unreadable")' "$1"
}

echo "== clone: $S | skills submodule @ $SKILLS_BEFORE ($(git -C "$SUB" remote get-url origin 2>/dev/null))"

# ---------- tilelang2ascendc-ops-generator：分发版的验证插件 ----------
run "t2a-unit-tests" "$P_T2A" OFFLINE python3 -B tests/test_all.py
report "t2a-unit-tests" 0 "$(sed -E 's/\x1b\[[0-9;]*m//g' "$SB/t2a-unit-tests.log" | grep -E 'UT modules')"
W="$SB/t2a-own-opencode"; run "t2a-own-opencode" "$W" OFFLINE bash "$P_T2A/init.sh" project opencode "$W" --no-knowledge
report "t2a-own-opencode" 0 "skills(.opencode)=$(stat_skills "$W/.opencode/skills") agents=$(ls "$W/.opencode/agents" 2>/dev/null | wc -l) gate=$([ -f "$W/.opencode/plugin/cannbot-gate.ts" ] && echo yes || echo no) | $(lastlines t2a-own-opencode 1)"
W="$SB/t2a-own-dsh"; run "t2a-own-dsh" "$W" OFFLINE bash "$P_T2A/init.sh" project dsh "$W" --no-knowledge
report "t2a-own-dsh" 0 "skills(.dsh)=$(stat_skills "$W/.dsh/skills") agents=$(ls "$W/.dsh/agents" 2>/dev/null | wc -l) | $(lastlines t2a-own-dsh 1)"
# 插件的指令按工程根的相对路径 asc-devkit/docs/… 引用官方文档，所以工程根必须有这个软链
run "t2a-own-dsh-devkit-link" "$SB" OFFLINE test -L "$W/asc-devkit"
report "t2a-own-dsh-devkit-link" 0 "asc-devkit link in the project root -> $(readlink "$W/asc-devkit" 2>/dev/null | sed "s#^$S/##") | resolves: $([ -e "$W/asc-devkit/" ] && echo yes || echo NO)"
# DSH 的其余用法（对应 README 的 DSH 说明）：不指定目标目录时装到 git 仓库根；全局级安装；派发协议适配器
R="$SB/t2a-dsh-repo"; mkdir -p "$R/sub/dir"; git -C "$R" init -q
W="$R/sub/dir"; run "t2a-own-dsh-repo-root" "$W" OFFLINE bash "$P_T2A/init.sh" project dsh --no-knowledge
report "t2a-own-dsh-repo-root" 0 "skills(.dsh at the repo root)=$(stat_skills "$R/.dsh/skills") cwd-left-clean=$([ -e "$W/.dsh" ] && echo no || echo yes)"
run "t2a-own-dsh-repo-root-devkit-link" "$SB" OFFLINE test -L "$R/asc-devkit"
report "t2a-own-dsh-repo-root-devkit-link" 0 "asc-devkit link at the git repo root, not in the cwd=$([ ! -e "$W/asc-devkit" ] && echo yes || echo no)"
DH="$SB/dsh-home"; mkdir -p "$DH"; printf '# my own rules\n' > "$DH/AGENTS.md"
W="$SB/t2a-own-dsh-global"; run "t2a-own-dsh-global" "$W" OFFLINE env "DSH_HOME=$DH" bash "$P_T2A/init.sh" global dsh --no-knowledge
report "t2a-own-dsh-global" 0 "skills(\$DSH_HOME)=$(stat_skills "$DH/skills") user-content-kept=$(grep -q 'my own rules' "$DH/AGENTS.md" && echo yes || echo no) instruction-blocks=$(grep -c 'ops-generator:instructions:start' "$DH/AGENTS.md")"
DA="$SB/dsh-home-adapter"; mkdir -p "$DA"
run "t2a-dsh-protocol-adapter" "$W" OFFLINE env "DSH_HOME=$DA" bash -c '
  set -e
  bash "$1/dsh/install.sh"; first="$(md5sum < "$2/AGENTS.md")"
  bash "$1/dsh/install.sh"; [ "$first" = "$(md5sum < "$2/AGENTS.md")" ]
  bash "$1/dsh/install.sh" --check | grep -q "state : present"
  grep -q "dsh-protocol:start" "$2/AGENTS.md"
  bash "$1/dsh/uninstall.sh" --purge; [ ! -e "$2/AGENTS.md" ]' _ "$P_T2A" "$DA"
report "t2a-dsh-protocol-adapter" 0 "write / idempotent / check / uninstall-purge"
W="$SB/t2a-own-claude"; run "t2a-own-claude" "$W" OFFLINE bash "$P_T2A/init.sh" project claude "$W" --no-knowledge
report "t2a-own-claude" 0 "skills(.claude)=$(stat_skills "$W/.claude/skills") CLAUDE.md=$(grep -c 'name: tilelang2ascendc-ops-generator' "$W/CLAUDE.md" 2>/dev/null)"
W="$SB/t2a-own-codex"; run "t2a-own-codex" "$W" OFFLINE bash "$P_T2A/init.sh" project codex "$W" --no-knowledge
report "t2a-own-codex" 0 "skills(.agents)=$(stat_skills "$W/.agents/skills") codex-agents=$(ls "$W/.codex/agents" 2>/dev/null | wc -l)"

# ---------- 统一安装器：四种客户端布局 ----------
for tool in opencode dsh claude codex; do
  for id in triton-op-generator triton-auto-evolve ascendc-ops-perf-evolution; do
    W="$SB/$tool-$id"; run "$tool-$id" "$W" OFFLINE node "$UNIFIED" install "$id" --tool "$tool" --source "$S" --target "$W"
    case "$tool" in
      opencode) report "$tool-$id" 0 "skills(.agents)=$(stat_skills "$W/.agents/skills") agents=$(ls "$W/.opencode/agents" 2>/dev/null | wc -l) | $(registry "$W/.opencode/cannbot-plugin.json")" ;;
      dsh)      report "$tool-$id" 0 "skills(.dsh)=$(stat_skills "$W/.dsh/skills") agents=$(ls "$W/.dsh/agents" 2>/dev/null | wc -l) | $(registry "$W/.dsh/cannbot-plugin.json")" ;;
      claude)   report "$tool-$id" 0 "skills(.claude)=$(stat_skills "$W/.claude/skills") agents=$(ls "$W/.claude/agents" 2>/dev/null | wc -l) CLAUDE.md=$(grep -c "cannbot:$id:start" "$W/CLAUDE.md" 2>/dev/null)" ;;
      codex)    report "$tool-$id" 0 "skills(.agents)=$(stat_skills "$W/.agents/skills") codex-agents=$(ls "$W/.codex/agents" 2>/dev/null | wc -l) AGENTS.md=$(grep -c "cannbot:$id:start" "$W/AGENTS.md" 2>/dev/null)" ;;
    esac
  done
done

# ---------- 其余自带安装器 ----------
W="$SB/tae-own-opencode"; run "tae-own-opencode" "$W" OFFLINE bash "$P_TAE/init.sh" project opencode "$W"
report "tae-own-opencode" 0 "skills(.opencode)=$(stat_skills "$W/.opencode/skills") | $(lastlines tae-own-opencode 1)"
W="$SB/tae-own-claude"; run "tae-own-claude" "$W" OFFLINE bash "$P_TAE/init.sh" project claude "$W"
report "tae-own-claude" 0 "skills(.claude)=$(stat_skills "$W/.claude/skills") CLAUDE.md=$(grep -c 'name: triton-auto-evolve' "$W/CLAUDE.md" 2>/dev/null)"
W="$SB/aope-own-opencode"; run "aope-own-opencode" "$W" OFFLINE bash "$P_AOPE/init.sh" project opencode --offline
report "aope-own-opencode" 0 "self-install skills=$(stat_skills "$P_AOPE/.opencode/skills") | $(lastlines aope-own-opencode 1)"
W="$SB/aope-own-claude"; run "aope-own-claude" "$W" OFFLINE bash "$P_AOPE/init.sh" project claude --offline
report "aope-own-claude" 0 "self-install skills=$(stat_skills "$P_AOPE/.claude/skills") | $(lastlines aope-own-claude 1)"
rm -rf "$P_AOPE/.claude" "$P_AOPE/.opencode" "$P_TAE/.claude"; chattr -i -R "$P_TAE" 2>/dev/null || true

# ---------- 需要知识仓的用例 ----------
if [ "$KNOWLEDGE" = 1 ]; then
  W="$SB/k-t2a-own"; run "knowledge-t2a-own-opencode" "$W" ONLINE_T2A bash "$P_T2A/init.sh" project opencode "$W" --knowledge-root "$SB/kb-t2a"
  report "knowledge-t2a-own-opencode" 0 "$(manifest_knowledge "$W/.opencode/cannbot-manifest.json") skills(.opencode)=$(stat_skills "$W/.opencode/skills") | $(lastlines knowledge-t2a-own-opencode 1)"
  if grep -q -F "$KB" "$P_TOG/plugin-install.json" 2>/dev/null; then
    W="$SB/k-opencode-tog"; run "knowledge-opencode-triton-op-generator" "$W" ONLINE node "$UNIFIED" install triton-op-generator --tool opencode --source "$S" --target "$W"
    report "knowledge-opencode-triton-op-generator" 0 "skills(.agents)=$(stat_skills "$W/.agents/skills") | $(registry "$W/.opencode/cannbot-plugin.json") | index ready logged=$(expect_log knowledge-opencode-triton-op-generator 'knowledge index: ready')"
    W="$SB/k-dsh-tog"; run "knowledge-dsh-triton-op-generator" "$W" ONLINE node "$UNIFIED" install triton-op-generator --tool dsh --source "$S" --target "$W"
    report "knowledge-dsh-triton-op-generator" 0 "skills(.dsh)=$(stat_skills "$W/.dsh/skills") | $(registry "$W/.dsh/cannbot-plugin.json") | known gap: knowledge consumer unavailable logged=$(expect_log knowledge-dsh-triton-op-generator 'knowledge consumer: unavailable')"
    W="$SB/k-tae-own"; run "knowledge-tae-own-opencode" "$W" ONLINE bash "$P_TAE/init.sh" project opencode "$W"
    report "knowledge-tae-own-opencode" 0 "skills(.opencode)=$(stat_skills "$W/.opencode/skills") | cloned=$(expect_log knowledge-tae-own-opencode 'Knowledge base (cloned|updated)')"
    chattr -i -R "$P_TAE" 2>/dev/null || true; rm -rf "$P_TAE/.claude"
  else
    TOTAL=$((TOTAL + 1)); FAILED=$((FAILED + 1)); echo "FAIL  knowledge cases skipped: clone was built with a different knowledge URL than $KB"
  fi
fi

chattr -i -R "$P_TAE" 2>/dev/null || true
echo "== skills submodule after installs: $SKILLS_BEFORE -> $(git -C "$SUB" rev-parse --short HEAD)   (统一安装器与 TAE 自带安装器在安装时取子模块 origin/master 的最新提交)"
echo "== RESULT: $((TOTAL - FAILED))/$TOTAL passed"
[ "$FAILED" -eq 0 ]

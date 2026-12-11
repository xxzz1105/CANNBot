#!/usr/bin/env python3
"""Apply this distribution's changes relative to upstream cannbot to an exported tree.

Default set — what the GitHub distribution needs in order to work:
  C1  triton-op-generator/plugin-install.json, triton-auto-evolve/plugin-install.json
      knowledge repository URL -> the trimmed knowledge repository
  C2  tilelang2ascendc-ops-generator/init.sh
      default knowledge repository URL (CANNBOT_KNOWLEDGE_REPO_URL still overrides it)
  C4  ascendc-ops-perf-evolution/init.sh
      remote knowledge installer URL and default knowledge repository URL
  C5  triton-auto-evolve/plugin-sources.json
      drop entries that no longer exist in cannbot-skills (skipped once upstream has fixed it)
  C8  tilelang2ascendc-ops-generator/init.sh
      pass CANNBOT_SKIP_KNOWLEDGE_RESOURCES through to the knowledge installer
      (same switch the unified installer already honours; default behaviour is unchanged)

Optional:
  --asc-devkit-env   C3: make the asc-devkit clone URL overridable (default URL unchanged)

Every text edit is an exact-anchor replacement applied once, and all anchors are checked
before anything is written, so a silent no-op or a double patch cannot happen.

usage: apply_patches.py <tree-root> [--asc-devkit-env]
env:   KNOWLEDGE_REPO_URL   default https://github.com/xxzz1105/CANNBot-knowledge.git
"""
import json
import os
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
ASC_ENV = "--asc-devkit-env" in sys.argv
KNOWLEDGE_URL = os.environ.get("KNOWLEDGE_REPO_URL", "https://github.com/xxzz1105/CANNBot-knowledge.git").strip()
if not KNOWLEDGE_URL.endswith(".git"):
    sys.exit("KNOWLEDGE_REPO_URL must be a .git URL (plugin-install.json clones it with --branch master)")

T2A = "plugins-community/tilelang2ascendc-ops-generator/init.sh"
AOPE = "plugins-community/ascendc-ops-perf-evolution/init.sh"
edits = []       # (path, old, new)
applied = []


def sub(path, old, new, tag):
    edits.append((path, old, new, tag))
    if tag not in applied:
        applied.append(tag)


# --- C1 ------------------------------------------------------------------------------
for rel in ("plugins-official/triton-op-generator/plugin-install.json",
            "plugins-community/triton-auto-evolve/plugin-install.json"):
    sub(rel, '"repository": "https://gitcode.com/cann/cannbot-knowledge.git"',
        f'"repository": "{KNOWLEDGE_URL}"', "C1")

# --- C2 ------------------------------------------------------------------------------
sub(T2A, 'KNOWLEDGE_REPO_URL="${CANNBOT_KNOWLEDGE_REPO_URL:-https://gitcode.com/cann/cannbot-knowledge.git}"',
    f'KNOWLEDGE_REPO_URL="${{CANNBOT_KNOWLEDGE_REPO_URL:-{KNOWLEDGE_URL}}}"', "C2")

# --- C4 ------------------------------------------------------------------------------
sub(AOPE, 'KNOWLEDGE_INSTALLER="https://raw.gitcode.com/cann/cannbot-knowledge/raw/master/install.sh"',
    f'KNOWLEDGE_INSTALLER="{KNOWLEDGE_URL[:-4]}/raw/master/install.sh"', "C4")
sub(AOPE, 'local target="$1" url="${KNOWLEDGE_REPO_URL:-https://gitcode.com/cann/cannbot-knowledge.git}"',
    f'local target="$1" url="${{KNOWLEDGE_REPO_URL:-{KNOWLEDGE_URL}}}"', "C4")

# --- C8 ------------------------------------------------------------------------------
sub(T2A, '''        --skip-repository-update \\
        ${KNOWLEDGE_PLATFORM:+--platform "$KNOWLEDGE_PLATFORM"} >"$log" 2>&1; then''',
    '''        --skip-repository-update \\
        ${CANNBOT_SKIP_KNOWLEDGE_RESOURCES:+--skip-resources} \\
        ${KNOWLEDGE_PLATFORM:+--platform "$KNOWLEDGE_PLATFORM"} >"$log" 2>&1; then''', "C8")

# --- C3 (optional) -------------------------------------------------------------------
if ASC_ENV:
    sub(T2A, 'git clone --quiet https://gitcode.com/cann/asc-devkit.git "$ASC_DEVKIT_DIR"',
        'git clone --quiet "${CANNBOT_ASC_DEVKIT_REPO:-https://gitcode.com/cann/asc-devkit.git}" "$ASC_DEVKIT_DIR"', "C3")

# ---- check every anchor first, then write -------------------------------------------
texts, seen = {}, {}
for path, old, new, tag in edits:
    file = root / path
    if not file.is_file():
        sys.exit(f"ANCHOR MISSING (file): {path}")
    text = texts.get(path) or file.read_text(encoding="utf-8")
    count = text.count(old)
    if count != 1:
        sys.exit(f"ANCHOR MISMATCH in {path} [{tag}]: expected exactly 1 occurrence, found {count}")
    texts[path] = text.replace(old, new, 1)
for path, text in texts.items():
    (root / path).write_text(text, encoding="utf-8")

# --- C5: only while upstream still carries the stale entries -------------------------
manifest = root / "plugins-community/triton-auto-evolve/plugin-sources.json"
data = json.loads(manifest.read_text(encoding="utf-8"))
kept = [s for s in data["skills"] if not s.startswith("plugins-community/cannbot-knowledge/")]
stale = len(data["skills"]) - len(kept)
if stale:
    if "infra/knowledge-ingest" not in kept:
        kept.append("infra/knowledge-ingest")
    manifest.write_text(json.dumps({**data, "skills": kept}, indent=2) + "\n", encoding="utf-8")
    applied.append("C5")
    note = f"(removed {stale} stale entries)"
else:
    note = "(skipped: no stale entries upstream)"

print("applied: " + ", ".join(applied) + f"   C5 {note}")

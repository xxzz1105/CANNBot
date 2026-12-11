#!/usr/bin/env python3
"""Derive the cannbot-skills closure of the four target plugins from upstream declarations.

Reads (via git plumbing only; nothing is executed from the repos):
  - frontmatter `skills:` lists in <plugin>/AGENTS.md and <plugin>/agents/*.md
  - <plugin>/plugin-sources.json (when the plugin has one)
locates each skill in cannbot-skills, and lists skills outside the closure that the
closure's text mentions by name (soft dependencies).

usage: skill-closure.py <cannbot-repo> <cannbot-sha> <skills-repo> <skills-sha> [--paths-out FILE]
"""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

PLUGINS = {
    "T2A": "plugins-community/tilelang2ascendc-ops-generator",
    "AOPE": "plugins-community/ascendc-ops-perf-evolution",
    "TAE": "plugins-community/triton-auto-evolve",
    "TOG": "plugins-official/triton-op-generator",
}
NOTES = {
    "knowledge-query": "（声明引用；opencode/claude 下由知识仓消费者安装提供，这里是 skills 仓内的通用检索工具副本，作离线兜底）",
}
TEXT_EXT = (".md", ".yaml", ".yml", ".py", ".json", ".sh", ".txt", ".cpp", ".h", ".html")
FRONTMATTER = re.compile(r"^---\n(.*?)\n---", re.S)
SKILLS_BLOCK = re.compile(r"^skills:\n((?:[ \t]+-[ \t]+.+\n?)*)(?=^\S|^---|\Z)", re.M)
SKILLS_ITEM = re.compile(r"^[ \t]+-[ \t]+(.+)$", re.M)


def git(repo, *args):
    result = subprocess.run(["git", "-C", repo, "-c", "core.quotePath=false", *args],
                            capture_output=True, text=True)
    return result.stdout if result.returncode == 0 else ""


def blob(repo, sha, path):
    return git(repo, "show", f"{sha}:{path}")


def frontmatter_skills(text):
    match = FRONTMATTER.match(text)
    if not match:
        return []
    block = SKILLS_BLOCK.search(match.group(1))
    return [item.strip() for item in SKILLS_ITEM.findall(block.group(1))] if block else []


def main():
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    cannbot, csha, skills, ksha = sys.argv[1:5]
    paths_out = sys.argv[sys.argv.index("--paths-out") + 1] if "--paths-out" in sys.argv else None

    rows = []
    for line in git(skills, "ls-tree", "-r", "-l", ksha).splitlines():
        meta, path = line.split("\t", 1)
        size = meta.split()[3]
        rows.append((path, int(size) if size.isdigit() else 0))
    index = {}
    for path, _ in rows:
        if path.endswith("/SKILL.md"):
            index.setdefault(path[: -len("/SKILL.md")].rsplit("/", 1)[-1], set()).add(path[: -len("/SKILL.md")])
    files_of, size_of = {}, {}
    for path, size in rows:
        parts = path.split("/")
        for depth in (2, 3):
            if len(parts) > depth:
                key = "/".join(parts[:depth])
                files_of[key] = files_of.get(key, 0) + 1
                size_of[key] = size_of.get(key, 0) + size

    need = {}
    for tag, plugin in PLUGINS.items():
        names, per_file = set(), {}
        agent_dir = f"{plugin}/agents/"
        agent_files = [f"{agent_dir}{p.rsplit('/', 1)[-1]}" for p in
                       git(cannbot, "ls-tree", "--name-only", csha, agent_dir).splitlines() if p.endswith(".md")]
        for path in [f"{plugin}/AGENTS.md"] + sorted(agent_files):
            per_file[path[len(plugin) + 1:]] = frontmatter_skills(blob(cannbot, csha, path))
            names.update(per_file[path[len(plugin) + 1:]])
        local = {p.rsplit("/", 1)[-1] for p in
                 git(cannbot, "ls-tree", "--name-only", csha, f"{plugin}/skills/").splitlines()}
        sources = json.loads(blob(cannbot, csha, f"{plugin}/plugin-sources.json") or "{}").get("skills", [])
        names.update(d.rstrip("/").rsplit("/", 1)[-1] for d in sources)
        print(f"# {tag} {plugin}")
        print(f"#   per-file frontmatter skills: " + "; ".join(f"{k}={len(v)}" for k, v in per_file.items())
              + f"; plugin-sources.json={len(sources)}; plugin-local={sorted(local & names)}")
        for name in sorted(names):
            if name in local:
                entry = need.setdefault(name, {"kind": "plugin-local", "users": set()})
            elif name in index:
                entry = need.setdefault(name, {"kind": "skills", "loc": None, "users": set()})
            else:
                entry = need.setdefault(name, {"kind": "MISSING", "users": set()})
            entry["users"].add(tag)

    closure, unresolved = {}, []
    for name in sorted(need):
        info = need[name]
        if info["kind"] == "plugin-local":
            continue
        if info["kind"] == "MISSING":
            unresolved.append(name)
            continue
        if len(index[name]) != 1:
            sys.exit(f"ambiguous skill location for {name}: {sorted(index[name])}")
        info["loc"] = next(iter(index[name]))
        closure[name] = info

    print("\n| # | Skill | 上游路径 | 文件数 | KiB | 使用插件 |")
    print("|---|---|---|---:|---:|---|")
    for number, name in enumerate(sorted(closure), 1):
        info = closure[name]
        print(f"| {number} | `{name}` | `{info['loc']}` | {files_of.get(info['loc'], 0)} | "
              f"{size_of.get(info['loc'], 0) / 1024:.0f} | {'、'.join(sorted(info['users']))}{NOTES.get(name, '')} |")
    total_files = sum(files_of.get(i["loc"], 0) for i in closure.values())
    total_size = sum(size_of.get(i["loc"], 0) for i in closure.values())
    print(f"\nTOTAL: {len(closure)} skills, {total_files} files, {total_size / 1048576:.2f} MiB "
          f"(whole cannbot-skills tree at this commit: {len(rows)} files, {sum(s for _, s in rows) / 1048576:.1f} MiB)")
    if unresolved:
        print("UNRESOLVED (declared but absent from cannbot-skills and not plugin-local): " + ", ".join(unresolved))

    paths = sorted(i["loc"] for i in closure.values())
    others = sorted(n for n in index if n not in closure and len(n) >= 5)
    with tempfile.TemporaryDirectory(prefix="cannbot-softdeps-") as tmp:
        pattern_file = pathlib.Path(tmp) / "patterns.txt"
        pattern_file.write_text("\n".join(others) + "\n")
        hits = git(skills, "grep", "-h", "-o", "-w", "-F", "-f", str(pattern_file), ksha, "--",
                   *[p + "/*" + ext for p in paths for ext in TEXT_EXT])
    counts = {}
    for name in hits.splitlines():
        counts[name.strip()] = counts.get(name.strip(), 0) + 1
    print("\nSOFT DEPS (skills outside the closure, mentioned by name inside it):")
    for name, count in sorted(counts.items(), key=lambda kv: -kv[1]):
        loc = sorted(index.get(name, [name]))[0]
        print(f"  {name:42s} mentions={count:4d}  {loc}  ({files_of.get(loc, 0)} files, {size_of.get(loc, 0) / 1024:.0f} KiB)")

    if paths_out:
        pathlib.Path(paths_out).write_text("\n".join(paths) + "\n")
        print(f"\nwrote {len(paths)} paths to {paths_out}")


if __name__ == "__main__":
    main()

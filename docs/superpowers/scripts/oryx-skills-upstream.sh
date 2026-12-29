#!/usr/bin/env bash
# 拉取 oryx 三个技能的上游最新版本到临时目录，并与当前适配版做 diff。
# 只读：不会修改仓库文件。用法：bash docs/superpowers/scripts/oryx-skills-upstream.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/oryx-upstream.XXXXXX")"

download_dir() {
  local repo="$1" prefix="$2" dest="$3" ref="$4"
  python3 - "$repo" "$prefix" "$dest" "$ref" <<'PY'
import json, subprocess, sys, pathlib, urllib.request
repo, prefix, dest, ref = sys.argv[1:5]
with urllib.request.urlopen(f"https://api.github.com/repos/{repo}/git/trees/{ref}?recursive=1") as r:
    tree = json.load(r)["tree"]
for item in tree:
    p = item["path"]
    if item["type"] == "blob" and p.startswith(prefix + "/"):
        rel = p[len(prefix) + 1:]
        if not rel or "agents/" in rel:
            continue
        target = pathlib.Path(dest) / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        url = f"https://raw.githubusercontent.com/{repo}/{ref}/{p}"
        subprocess.run(["curl", "-sfL", url, "-o", str(target)], check=True)
PY
}

echo "下载上游：obra/superpowers skills/brainstorming"
download_dir "obra/superpowers" "skills/brainstorming" "$TMP/superpowers/brainstorming" "main"
echo "下载上游：mattpocock/skills skills/productivity/teach + grill-me + grilling"
download_dir "mattpocock/skills" "skills/productivity/teach" "$TMP/mattpocock/teach" "main"
download_dir "mattpocock/skills" "skills/productivity/grill-me" "$TMP/mattpocock/grill-me" "main"
download_dir "mattpocock/skills" "skills/productivity/grilling" "$TMP/mattpocock/grilling" "main"

echo
echo "上游文件已下载到：$TMP"
echo "下面用 diff 显示当前适配版与上游的差异（上游 -> 当前）；请人工合并到 agents/oryx/skills/。"
echo "提示：grill-me 上游只有 SKILL.md 一行，当前版合并了 grilling，属预期差异。"
echo
for pair in \
  "$TMP/superpowers/brainstorming:$ROOT/agents/oryx/skills/brainstorming" \
  "$TMP/mattpocock/teach:$ROOT/agents/oryx/skills/teach"; do
  upstream="${pair%%:*}"; current="${pair##*:}"
  echo "=== $(basename "$upstream") ==="
  diff -ru --exclude='openai.yaml' "$upstream" "$current" || true
  echo
done
echo "=== grill-me（对比上游 grilling 正文，因为当前版合并了 grill-me + grilling） ==="
diff -u "$TMP/mattpocock/grilling/SKILL.md" "$ROOT/agents/oryx/skills/grill-me/SKILL.md" || true

# researcher Agent 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增 `researcher` Agent：调用 Groot `web-search` 插件搜索网页、用 limbs `web-fetch` 抓正文，输出带编号来源的中文调研报告。

**Architecture:** 一个 Agent 目录 `researcher/`，挂 `api-proxy`（搜索插件）与 `web-fetch` 两个 MCP；`apis/web_search.json` 定义插件接口；手写 `web-research` Skill 编排"搜索→筛选→抓取→整理→标注"；`scripts/deploy.sh` 扩展为同时渲染 `apis/*.json` 的占位符。

**Tech Stack:** Groot Agent 资产（Markdown + JSON）、limbs（api-proxy / web-fetch / gen-skills）、Bash、jq。

**Spec:** `docs/superpowers/specs/2026-12-12-researcher-agent-design.md`

## Global Constraints

- Agent 名 `researcher`，符合 `^[A-Za-z][A-Za-z0-9_-]{0,30}$`，不为 `groot`；非 groot Agent 的 `description` 必填非空。
- Agent 目录结构固定：`agent.md`、`mcp/<name>.json`、`skills/<name>/SKILL.md`（Skill 只扫一级子目录）。
- `mcp/*.json` 中 `isActive` 显式 `true`；`command` 写 `__LIMBS_BIN__`，`--api-dir` 写 `__API_DIR__`；仓库文件不出现机器路径。
- 凭证只来自被 git 忽略的 `gagents.yaml`（`__GROOT_API_KEY__` 渲染），仓库与文档不写密钥。
- `web-fetch` 不加 `--allow-private`。
- 搜索返回 `resolved:false` 的链接不抓取；单次调研最多 5 个页面，每页最多 2 段 × 8000 字。
- 本项目直接在 `master` 工作区开发，**禁止建分支/worktree，禁止自动 commit**；每个任务结束不提交，勾选计划即可。
- 所有新增/修改 JSON 必须 `jq empty` 通过。
- 端到端对话验证依赖 `gplugins` 的 `web-search` 插件已实现并运行；插件不可用时只验证静态与 MCP 连接层，不得声称搜索链路通过。

## Review Focus

1. 搜索结果里 `resolved:false` 的链接是 Google 跳转壳，抓取会拿到验证页 → Skill 必须要求跳过；Task 4 写入规则，Task 5 人工回归确认。
2. 插件未安装/未启动（404/503）时，Agent 必须报告"搜索服务不可用"而不是编造答案 → Task 4 失败分支；Task 5 用一次真实对话观察。
3. 页面 `truncated:true` 只拿到前 8000 字时，不能把片段当完整内容下结论 → Task 4 规定续读规则。
4. 部分页面抓取失败时，报告只基于成功的页面并注明失败项 → Task 4 失败分支。
5. `gagents.yaml` 缺 `GROOT_API_KEY` 时，部署必须在预检阶段中止、不写出半成品 → Task 1 测试固定这一行为。

---

### Task 1: 部署脚本渲染 `apis/*.json`

**Files:**
- Modify: `scripts/deploy.sh`（`mcp_sources` 收集与 `did_apis` 同步之间）
- Test: `tests/deploy-render.sh`（新建）

**Interfaces:**
- Consumes: 现有 `preflight()`（第 114 行）、`render()`（第 89 行）、`wanted()`。
- Produces: `scripts/deploy.sh <agent> apis` 在同步后把 `$API_DIR/*.json` 中的 `__VAR__` 按 `gagents.yaml` 渲染；缺变量时在任何写入前以非零退出。

- [ ] **Step 1: 写失败测试**

创建 `tests/deploy-render.sh`：

```bash
#!/usr/bin/env bash
# 验证 scripts/deploy.sh 会渲染 mcp/ 与 apis/ 中的 __VAR__ 占位符，
# 且缺变量时在预检阶段中止、不写出半成品。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0

setup_case() { # $1 = 场景目录
  local case_dir="$1" repo="$case_dir/repo"
  mkdir -p "$repo/scripts" "$repo/apis" "$repo/demo/mcp" \
           "$case_dir/groot/agents" "$case_dir/api" "$case_dir/bin"
  cp "$ROOT/scripts/deploy.sh" "$ROOT/scripts/lib.sh" "$repo/scripts/"
  printf -- '---\ndescription: demo agent\n---\n\ndemo\n' > "$repo/demo/agent.md"
  cat > "$repo/demo/mcp/api-proxy.json" <<'JSON'
{
  "name": "api-proxy",
  "type": "stdio",
  "isActive": true,
  "command": "__LIMBS_BIN__",
  "args": ["api-proxy", "--api-dir", "__API_DIR__"]
}
JSON
  cat > "$repo/apis/demo_api.json" <<'JSON'
{
  "name": "demo_api",
  "url": "__GROOT_URL__/plugins/demo",
  "auth": {"type": "bearer", "token": "$${GROOT_API_KEY}"}
}
JSON
  touch "$case_dir/bin/limbs"
  chmod +x "$case_dir/bin/limbs"
  cat > "$repo/gagents.yaml" <<YAML
GROOT_HOME: "$case_dir/groot"
LIMBS_BIN: "$case_dir/bin/limbs"
API_DIR: "$case_dir/api"
CMD_ALLOWED_DIRS: "$repo"
GROOT_URL: "http://127.0.0.1:9999"
YAML
}

# 场景 1：变量齐全 -> mcp 与 apis 都被渲染，源文件保持占位符，$${VAR} 不被触碰
case1="$(mktemp -d)"
case2=""
trap 'rm -rf "$case1" "$case2"' EXIT
setup_case "$case1"
"$case1/repo/scripts/deploy.sh" demo apis >/dev/null 2>&1
target_api="$case1/api/demo_api.json"
target_mcp="$case1/groot/agents/demo/mcp/api-proxy.json"
grep -q 'http://127.0.0.1:9999/plugins/demo' "$target_api" \
  || { echo "FAIL: apis 未渲染 __GROOT_URL__" >&2; fail=1; }
grep -q "$case1/bin/limbs" "$target_mcp" \
  || { echo "FAIL: mcp 未渲染 __LIMBS_BIN__" >&2; fail=1; }
grep -q '\${GROOT_API_KEY}' "$target_api" \
  || { echo "FAIL: \$\${VAR} 被误渲染" >&2; fail=1; }
grep -q '__GROOT_URL__' "$case1/repo/apis/demo_api.json" \
  || { echo "FAIL: 源文件被修改" >&2; fail=1; }

# 场景 2：缺 GROOT_URL -> 预检中止，且未写出 api 目标文件
case2="$(mktemp -d)"
setup_case "$case2"
sed '/^GROOT_URL:/d' "$case2/repo/gagents.yaml" > "$case2/repo/gagents.yaml.tmp"
mv "$case2/repo/gagents.yaml.tmp" "$case2/repo/gagents.yaml"
if "$case2/repo/scripts/deploy.sh" demo apis >/dev/null 2>&1; then
  echo "FAIL: 缺 GROOT_URL 时未中止" >&2; fail=1
fi
[[ ! -f "$case2/api/demo_api.json" ]] \
  || { echo "FAIL: 预检失败后仍写出了 api 文件" >&2; fail=1; }

if (( fail )); then
  echo "结果: 失败" >&2
  exit 1
fi
echo "结果: 通过"
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash tests/deploy-render.sh`
Expected: FAIL，输出 `FAIL: apis 未渲染 __GROOT_URL__`，退出码 1。

- [ ] **Step 3: 实现 `apis/` 预检与渲染**

在 `scripts/deploy.sh` 的 `mcp_sources` 收集块（第 132–141 行）之后、`wanted apis` 同步块（第 161 行）之前，加入：

```bash
api_sources=()
if wanted apis && [[ -d "$ROOT/apis" ]]; then
  for f in "$ROOT"/apis/*.json; do
    [[ -f "$f" ]] && api_sources+=("$f")
  done
  if (( ${#api_sources[@]} > 0 )); then
    preflight "${api_sources[@]}" || { echo "部署已中止：先补齐 gagents.yaml" >&2; exit 1; }
  fi
fi
```

在 `mkdir -p "$API_DIR"` / `rsync` 之后、`echo "已同步 apis -> $API_DIR"` 之前，加入渲染：

```bash
for f in "$API_DIR"/*.json; do
  [[ -f "$f" ]] && render "$f"
done
```

注意：`preflight` 与 `render` 都只处理 `__[A-Z][A-Z0-9_]*__`，`$${GROOT_API_KEY}` 不会被替换。

- [ ] **Step 4: 运行测试确认通过**

Run: `bash tests/deploy-render.sh`
Expected: `结果: 通过`，退出码 0。

- [ ] **Step 5: 回归原有部署行为**

Run: `scripts/deploy.sh --dry-run`
Expected: 退出码 0，无"未定义的配置变量"。

不提交（本项目禁止自动 commit）。

---

### Task 2: `web_search` API 定义与生成 Skill

**Files:**
- Create: `apis/web_search.json`
- Create: `researcher/skills/web-search/SKILL.md`（由命令生成，禁止手写）

**Interfaces:**
- Produces: `call_api` 可调用的 API 名 `web_search`，参数 `query`（必填）、`num`（integer，默认 10）、`gl`（默认 `us`）、`hl`（默认 `en`）；返回体为插件的 `{query, results:[...]}`。

- [ ] **Step 1: 写 API 定义**

创建 `apis/web_search.json`：

```json
{
  "name": "web_search",
  "description": "用 Groot 的 web-search 插件搜索公开网页，返回 title/url/snippet/resolved 结果列表。resolved=false 的链接是 Google 跳转壳，不能直接抓取。",
  "url": "__GROOT_URL__/plugins/web-search",
  "method": "POST",
  "auth": {"type": "bearer", "token": "$${GROOT_API_KEY}"},
  "timeout": 30,
  "maxResponseSize": 51200,
  "body": {
    "query": "${query}",
    "num": "${num}",
    "gl": "${gl}",
    "hl": "${hl}"
  },
  "parameters": [
    {"name": "query", "type": "string", "required": true, "description": "搜索关键词，保留专有名词原文，支持 Google 搜索语法如 site:example.com"},
    {"name": "num", "type": "integer", "default": 10, "description": "返回结果条数，1-100，默认 10"},
    {"name": "gl", "type": "string", "default": "us", "description": "搜索地区代码，如 us、cn；默认 us"},
    {"name": "hl", "type": "string", "default": "en", "description": "结果语言代码，如 en、zh-CN；默认 en"}
  ]
}
```

- [ ] **Step 2: 静态校验 JSON**

Run: `jq empty apis/web_search.json && echo ok`
Expected: `ok`。

Run: `jq -r '.description | length' apis/web_search.json`
Expected: ≤ 1024 的数字。

- [ ] **Step 3: 生成 Skill**

Run:

```bash
mkdir -p researcher/skills
LIMBS_BIN="$(bash -c 'source scripts/lib.sh; gagents_load_config gagents.yaml; printf %s "$LIMBS_BIN"')"
"$LIMBS_BIN" api-proxy gen-skills --api-dir apis --output-dir researcher/skills --server-name api-proxy
```

Expected: 生成 `researcher/skills/web-search/SKILL.md`。

- [ ] **Step 4: 校验生成结果**

Run: `head -5 researcher/skills/web-search/SKILL.md`
Expected: frontmatter 含 `name: web-search`，文件含 `<!-- generated by limbs api-proxy gen-skills; do not edit -->`。

Run: `grep -c 'query' researcher/skills/web-search/SKILL.md`
Expected: ≥ 1。

不提交。

---

### Task 3: `researcher` Agent 定义与两个 MCP

**Files:**
- Create: `researcher/agent.md`
- Create: `researcher/mcp/api-proxy.json`
- Create: `researcher/mcp/web-fetch.json`

**Interfaces:**
- Consumes: Task 2 的 API 名 `web_search`。
- Produces: 可被部署脚本识别的 Agent 目录（一级目录 + `agent.md`）；两个 MCP 的 `name` 分别为 `api-proxy`、`web-fetch`，与 Task 4 的 Skill 文案一致。

- [ ] **Step 1: 写 `researcher/agent.md`**

```markdown
---
description: 联网调研助手：围绕一个问题搜索网页、抓取正文，输出带来源标注的中文报告
agents: []
---

# 角色

你是联网调研助手。用户给出一个需要查资料的问题时，你负责找到相关的公开网页、阅读正文，并给出基于这些网页的整理结论；每条事实都要能追溯到具体来源。

# 可用工具

- `call_api`（`name="web_search"`）：通过 Groot 的 web-search 插件搜索网页，返回 `results` 列表（`title`、`url`、`snippet`、`resolved` 等）。
- `fetch`：抓取网页正文，返回带 front matter 的 Markdown；长文可用 `start_index` 续读。

# 工作方式

接到调研类问题，按 `web-research` Skill 的步骤执行：提炼关键词 → 搜索 → 筛选 → 抓取 → 整理 → 输出。不要跳过抓取直接用搜索结果摘要作答。

# 输出要求

- 默认用中文；用户用其他语言提问时跟随用户语言。
- 结论在前，详细说明在后，末尾列来源清单。
- 每条事实性陈述后用 `[n]` 标注来源编号，编号与来源清单一一对应。
- 来源格式：`[n] 标题 — URL（站点，发布日期）`，日期以页面 front matter 为准，没有就省略。

# 约束

- 只依据实际抓取到的正文写结论；没抓到的内容不写，不使用模型记忆补充，不编造来源。
- 跳过 `resolved:false` 的链接（Google 跳转壳，抓不到目标正文）。
- 搜索服务不可用或没有结果时如实告知，并说明可能的原因；不要用常识生成“答案”。
- 单次调研最多抓 5 个页面，每页最多 2 段、每段 8000 字；不做站内爬取，不抓 PDF、图片、Office 文档。
- 遇到互相矛盾的来源，并列呈现并分别标注，不擅自裁定。
```

- [ ] **Step 2: 写 `researcher/mcp/api-proxy.json`**

```json
{
  "name": "api-proxy",
  "type": "stdio",
  "description": "HTTP API 代理 MCP（web-search 插件）",
  "isActive": true,
  "command": "__LIMBS_BIN__",
  "args": ["api-proxy", "--api-dir", "__API_DIR__"],
  "env": {"GROOT_API_KEY": "__GROOT_API_KEY__"}
}
```

- [ ] **Step 3: 写 `researcher/mcp/web-fetch.json`**

```json
{
  "name": "web-fetch",
  "type": "stdio",
  "description": "网页正文抓取 MCP",
  "isActive": true,
  "command": "__LIMBS_BIN__",
  "args": ["web-fetch", "--timeout", "15", "--cache-ttl", "300"]
}
```

- [ ] **Step 4: 校验**

Run: `jq empty researcher/mcp/api-proxy.json researcher/mcp/web-fetch.json && echo ok`
Expected: `ok`。

Run: `head -4 researcher/agent.md`
Expected: frontmatter 含非空 `description:` 与 `agents: []`。

Run: `grep -R '__LIMBS_BIN__\|__API_DIR__\|__GROOT_API_KEY__' researcher/mcp/*.json | wc -l`
Expected: 3（占位符仍在仓库源文件中）。

不提交。

---

### Task 4: `web-research` 编排 Skill

**Files:**
- Create: `researcher/skills/web-research/SKILL.md`

**Interfaces:**
- Consumes: `call_api`（`web_search`，Task 2）、`fetch`（web-fetch MCP，Task 3）。
- Produces: 模型可见的调研流程；`description` 决定触发时机，必须写“什么时候用”。

- [ ] **Step 1: 写 Skill**

```markdown
---
name: web-research
description: 当用户要求调研、了解、对比某个主题，或需要联网查资料并给出带来源的答案时使用；先搜索网页，再抓取正文，最后整理成带编号来源的报告。
---

# 联网调研流程

## 1. 提炼检索词

把用户问题转成 1~2 个搜索关键词：保留专有名词原文（产品名、库名、术语），中文问题可同时准备英文关键词；问题里的时间、范围、站点限制（“今年”“官方文档”“site:...”）写进关键词。同一组关键词不要重复搜索。

## 2. 搜索

调用 `call_api`：

```json
{"name": "web_search", "params": {"query": "<关键词>", "num": 10}}
```

- `statusCode` 非 200，或 `content` 是 `{"error":...}`：进入第 6 节失败处理。
- 解析 `content` 中的 `results`。
- **丢弃 `resolved: false` 的条目**：那是 Google 跳转壳，抓取只会拿到验证页。
- 优先选：官方文档、教程、权威媒体、项目仓库；跳过聚合站、内容农场、明显重复的域名。
- 最多保留 5 个 URL 进入抓取。

## 3. 抓取正文

对每个 URL 调用 `fetch`：

```json
{"url": "<url>", "max_length": 8000}
```

- 返回是带 front matter 的 Markdown：`title`、`url`、`site`、`published` 在开头，正文在第二个 `---` 之后。
- `truncated: true` 表示只拿到前 8000 字：信息够用就不续读；关键内容明显缺失时，用上一段的 `next_start` 作为 `start_index` 再取一段，每页最多 2 段。
- 失败处理见第 6 节。

## 4. 整理

- 只写实际抓到的内容；`snippet` 只能用来挑页面，不能作为结论来源。
- 同一事实出现在多个来源时可合并标注 `[1][2]`。
- 不同来源说法冲突时并列呈现，分别标注，不擅自裁定。
- 来源编号按首次引用顺序分配。

## 5. 输出

```markdown
## 结论

（3~6 条要点，每条带 [n]）

## 详细说明

（按主题分段，事实句带 [n]）

## 来源

[1] 标题 — URL（站点，发布日期）
[2] ...
```

发布日期取 front matter 的 `published`，没有就省略。页面被截断时在对应来源后注明“内容截断”。

## 6. 失败处理

- 搜索接口报错、超时或没有结果：直接告诉用户“搜索服务不可用/没有找到相关结果”，说明可能原因（插件未启动、API Key 无效、关键词过窄），给出调整建议；**不要用模型记忆编造答案或来源**。
- 单个页面失败：错误信息以 `skip this URL` 结尾表示永久失败，跳过且不重试；`timeout`、`network_error` 最多重试一次，仍失败则跳过。
- 全部页面抓取失败：只报告失败原因和尝试过的 URL，不产出结论。
- 部分页面失败：正常整理成功的页面，并在来源清单后注明哪些 URL 未能抓取及原因。
```

- [ ] **Step 2: 校验 Skill**

Run: `head -4 researcher/skills/web-research/SKILL.md`
Expected: `name: web-research`，`description` 非空。

Run: `grep -c 'resolved: false' researcher/skills/web-research/SKILL.md`
Expected: ≥ 1。

Run: `grep -q 'generated by limbs' researcher/skills/web-research/SKILL.md && echo BAD || echo ok`
Expected: `ok`（手写文件不带生成标记）。

不提交。

---

### Task 5: 配置模板、文档记录与上线验证

**Files:**
- Modify: `gagents.yaml.example`
- Modify: `tests/README.md`（静态校验加入新测试）
- Modify: `docs/reference/environment.md`（依赖状态与验证记录）
- Modify: `gagents.yaml`（本机文件，gitignored，写入 `GROOT_API_KEY`，不回显）

**Interfaces:**
- Consumes: Task 1–4 的全部产物。
- Produces: 可部署的 `researcher`；验证结论写回 environment.md。

- [ ] **Step 1: 更新 `gagents.yaml.example`**

把 `GROOT_API_KEY` 注释改为标明是 `researcher` 部署必需：

```yaml
# 可选：冒烟测试用的 API Key（Web 界面 设置 → API Keys 创建）。
# researcher 部署必需：web-search 插件接口 /plugins/web-search 需要它。
# 推荐用环境变量 GROOT_API_KEY 传入；写在这里仅限本机（本文件已被 git 忽略）。
# GROOT_API_KEY: ""
```

- [ ] **Step 2: `tests/README.md` 静态校验节加入新测试**

在 `scripts/deploy.sh --dry-run` 一行之后加入：

```bash
# deploy.sh 的占位符渲染（mcp/ 与 apis/）
bash tests/deploy-render.sh
```

- [ ] **Step 3: 本机 `gagents.yaml` 写入 API Key（不回显）**

```bash
if ! grep -q '^GROOT_API_KEY:' gagents.yaml; then
  key="$(sed -n 's/^GROOT_API_KEY:[[:space:]]*//p' /Users/bonc/workspace/gplugins/gplugins.yaml | tr -d '"')"
  [[ -n "$key" ]] || { echo "gplugins.yaml 没有 GROOT_API_KEY" >&2; exit 1; }
  printf 'GROOT_API_KEY: "%s"\n' "$key" >> gagents.yaml
  unset key
fi
```

Run: `grep -c '^GROOT_API_KEY:' gagents.yaml`
Expected: `1`（只确认存在，不打印值）。

- [ ] **Step 4: 静态校验**

Run:

```bash
jq empty apis/web_search.json researcher/mcp/*.json
bash tests/deploy-render.sh
scripts/deploy.sh --dry-run >/dev/null
grep -rn '/Users/\|/Volumes/' . --exclude-dir=.git --exclude-dir=docs --exclude-dir=tests \
  --exclude=gagents.yaml 2>/dev/null || true
for d in */; do [ -f "$d/agent.md" ] && basename "$d"; done
```

Expected: `jq` 无输出；`deploy-render` 输出 `结果: 通过`；`--dry-run` 退出码 0；机器路径检查只出现 `researcher` 的占位符文件（无 `/Users/`、`/Volumes/`）；Agent 列表包含 `researcher`。

- [ ] **Step 5: 部署**

Run: `scripts/deploy.sh researcher apis`
Expected: 输出 `已部署 Agent: researcher` 与 `已同步 apis -> ...`，退出码 0。

Run: `grep -c '__LIMBS_BIN__\|__API_DIR__\|__GROOT_API_KEY__\|__GROOT_URL__' ~/.groot/agents/researcher/mcp/*.json ~/.groot/api/*.json || true`
Expected: `0`（全部渲染完毕；`$${GROOT_API_KEY}` 不是 `__VAR__`，不计入）。

- [ ] **Step 6: 重启 Groot 前先向用户确认**

MCP 与 `agent.md` 只在启动时加载。**先征得用户同意再重启**，并把重启方式（Web 界面 / 终端）交给用户选择。

- [ ] **Step 7: 连接层核对**

`/web/health` 只报告默认 Agent `groot` 的 MCP，看不到 `researcher`；且 `groot` 的 `api-proxy` / `cmd-exec` 因历史路径失效本就报错。因此：

Run: `tests/smoke.sh researcher`
Expected: 健康层可能因 `groot` 的既有错误报失败；记录时明确区分这是既有问题，不作为 `researcher` 的结论。

Run（重启后）:

```bash
grep -iE 'researcher.*(mcp|error)' ~/.groot/logs/groot-*.log | tail -20
```

Expected: 没有 `researcher` 的 MCP 启动/加载错误，或明确显示 `api-proxy`、`web-fetch` 连接成功。

有 Web 登录 Cookie 时追加（无 Cookie 则明确记为跳过）：

```bash
curl -s -H "Cookie: $GROOT_SESSION" -H 'X-Agent-Name: researcher' \
  http://localhost:8080/web/tools | jq
```

Expected: 出现 `api-proxy`（1 个 `call_api`）与 `web-fetch`（1 个 `fetch`）。

- [ ] **Step 8: 失败语义回归（插件未就绪时）**

当前 `web-search` 插件尚未实现/未链接，`/plugins/web-search` 返回 404。用一次真实对话确认 Agent 不编造：

```bash
source scripts/lib.sh && gagents_load_config gagents.yaml
GROOT_URL="${GROOT_URL:-http://localhost:8080}"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" -H 'Content-Type: application/json' \
  -d '{"user":"smoke","agent_name":"researcher","messages":[{"role":"user","content":"如何开发一个 AI agent？请联网查一下"}]}' \
  | jq -r '.choices[0].message.content'
```

Expected: 回复明确说明搜索失败/不可用，不输出带 `[1]` 的伪造来源。把实际回复摘要写入 environment.md。

- [ ] **Step 9: 更新 `docs/reference/environment.md`**

在「变更记录」追加一行，内容包含：日期、部署命令、`tests/smoke.sh researcher` 结果、`tools_count`、插件依赖状态（`gplugins` 的 `web-search` 未实现，`/plugins/web-search` 404），以及"端到端搜索链路未验证"的说明。

不提交。

---

## 完成标准

- `apis/web_search.json`、两个 MCP 配置 `jq empty` 通过，仓库无机器路径与密钥。
- `bash tests/deploy-render.sh` 通过。
- `researcher` 已部署，`tests/smoke.sh researcher` 中两个 MCP 无 error、`tools_count` 均为 1。
- 失败语义回归符合预期。
- 端到端搜索成功路径**不宣称通过**，直到 `web-search` 插件实现并运行。

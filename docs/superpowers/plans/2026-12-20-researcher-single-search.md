# researcher 单次搜索实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把 researcher 的调研流程改为「1 组关键词、1 次 `web_search`、1 次 `fetch_many` 抓全部有效 URL」。

**Architecture:** 只改提示词类资产：`web-research` Skill 定义流程与预算，`agent.md` 写约束，`researcher/README.md` 同步说明。不涉及代码、JSON 或生成物。

**Tech Stack:** Markdown 资产（Groot Agent / Skill）。

**Spec:** `docs/superpowers/specs/2026-12-20-researcher-single-search-design.md`

## Global Constraints

- 不修改 `apis/web_search.json`、`researcher/mcp/*.json`、`researcher/skills/web-search/SKILL.md`（生成物）。
- 不写机器路径、不写凭证。
- 不自动 commit（项目宪法：commit 必须由用户明确要求）。
- 部署与重启属于运行期动作，重启需用户确认；无凭证时明确记录跳过的验证层。

## Review Focus

- Skill 与 `agent.md` 的预算措辞必须一致（都写「搜索 1 次、`fetch_many` 1 次、不追加第二次搜索、不重试」）。
- `web-search/SKILL.md` 的生成标记与内容保持不变。

---

### Task 1: 修改 `web-research` Skill

**Files:**
- Modify: `researcher/skills/web-research/SKILL.md`

**Interfaces:**
- Consumes: 无
- Produces: 单次搜索流程文案（1 组关键词、搜索 1 次、`fetch_many` 1 次、400 不重试）

- [ ] **Step 1: 修改「1. 提炼检索词」**

改为：把用户问题转成 1 个搜索关键词；保留专有名词原文（产品名、库名、术语）；问题里的时间、范围、站点限制（“今年”“官方文档”“site:...”）写进关键词。删除「1~2 个」「中文问题可同时准备英文关键词」「同一组关键词不要重复搜索」。

- [ ] **Step 2: 修改「2. 搜索」**

- `statusCode` 为 400：参数不合法（`query` 为空或 `num` 越界），按失败处理，不重试。
- 工具调用预算改为：「搜索只调用 1 次，对应 1 次 `fetch_many`（只调用 1 次）；不追加第二次搜索。」

- [ ] **Step 3: 修改「3. 批量抓取」**

- 去掉「每次搜索得到的 URL 各自放进一次 `fetch_many` 调用，检索与抓取一对一」的两次搜索语境，改为「把该次搜索得到的全部有效 URL 按顺序放进同一次 `fetch_many` 调用」。
- 第一条 bullet 改为：一次搜索 → 一次 `fetch_many`：把该次搜索的全部有效 URL 按顺序放进同一次调用；不追加搜索，不拆分调用，也不要逐条调用 `fetch`。
- `[n]` 编号说明去掉「每次调用各自从 `[1]` 开始编号，跨调用不连续」。
- 保留其余 bullet 与「`fetch` 只用于用户直接给出单个链接、或只读一个页面的场景」。

- [ ] **Step 4: 修改「6.3 整体情况」**

「搜索返回 400：修正关键词或 `num` 后最多重试一次。」改为「搜索返回 400：参数不合法，按失败处理，不重试。」

- [ ] **Step 5: 静态检查**

Run: `grep -n "1~2\|最多 2 次\|第二次搜索\|两次搜索\|重试一次" researcher/skills/web-research/SKILL.md`
Expected: 无输出（或仅剩与搜索次数无关的重试措辞，需逐条确认）。

### Task 2: 修改 `agent.md`

**Files:**
- Modify: `researcher/agent.md`

**Interfaces:**
- Consumes: Task 1 的预算措辞
- Produces: 与 Skill 一致的约束文案

- [ ] **Step 1: 修改「工作方式」**

改为：接到调研类问题，按 `web-research` Skill 的步骤执行：提炼关键词 → 搜索 1 次 → 把该次返回的全部有效 URL 一次交给 `fetch_many` → 整理 → 输出。不要追加第二次搜索，不要逐条调用 `fetch`。不要跳过抓取直接用搜索结果摘要作答。

- [ ] **Step 2: 修改「约束」中的单次调研条目**

改为：「单次调研：搜索只调用 1 次，把该次搜索返回的全部有效 URL 一次交给 `fetch_many`（只调用 1 次）；不追加第二次搜索，不逐条调用 `fetch`。」

- [ ] **Step 3: 静态检查**

Run: `grep -n "最多 2 次\|第二次搜索\|两次搜索" researcher/agent.md`
Expected: 无输出。

### Task 3: 同步 `researcher/README.md`

**Files:**
- Modify: `researcher/README.md`

**Interfaces:**
- Consumes: Task 1、Task 2 的流程
- Produces: 手册描述

- [ ] **Step 1: 更新资产表 `web-research` 行**

改为「手写编排：提炼 1 组关键词 → 搜索 1 次 → 一次批量抓取该次全部有效 URL → 整理 → 输出，含失败分支」。

- [ ] **Step 2: 更新第 7 节常见故障**

补一行：「每次调研搜索了两次 | `agent.md` / `web-research` Skill 还是旧版（允许 1~2 组关键词、最多 2 次搜索） | 部署 `researcher` 后重启 Groot（`agent.md` 只在启动时读取）；Skill 实时生效」。

- [ ] **Step 3: 静态检查**

Run: `grep -n "1~2\|最多 2 次\|第二次搜索\|两次搜索" researcher/README.md`
Expected: 仅新补的排错行含「两次」描述（旧版症状说明），无流程性描述。

### Task 4: 整体验证

**Files:** 无

- [ ] **Step 1: 确认生成物未改动**

Run: `git status --short`
Expected: 只出现 `researcher/agent.md`、`researcher/skills/web-research/SKILL.md`、`researcher/README.md` 与设计/计划文档，不含 `researcher/skills/web-search/SKILL.md`、`apis/*.json`、`researcher/mcp/*.json`。

- [ ] **Step 2: JSON 校验**

Run: `find . -path ./.git -prune -o -name '*.json' -print0 | xargs -0 -n1 jq empty`
Expected: 无输出、退出码 0。

- [ ] **Step 3: 部署预检**

Run: `scripts/deploy.sh --dry-run researcher`
Expected: 预检通过且清单不含 `researcher/README.md`。若本机缺 `gagents.yaml` 则记录跳过原因。

- [ ] **Step 4: 冒烟**

Run: `tests/smoke.sh researcher`（有 `GROOT_API_KEY` 时带上）
Expected: 健康检查无 MCP `error`，结果「通过」。服务未启动或无凭证时明确记录被跳过的层级。

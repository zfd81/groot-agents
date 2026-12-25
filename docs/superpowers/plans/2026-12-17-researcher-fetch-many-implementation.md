# researcher 批量抓取（fetch_many）实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 让 researcher 用一次 `fetch_many` 抓取一次搜索得到的全部有效 URL，替代逐条 `fetch`。

**Architecture:** 只改仓库侧资产，不动 limbs 与 Groot：`mcp/web-fetch.json` 固定 `fetch_many` 的五个启动参数；`agent.md` 与 `web-research/SKILL.md` 把抓取步骤改为「一次批量 + 少量续读」；README 与参考文档同步。Skill 是每次请求实时扫描的，MCP 与 `agent.md` 需要重启 Groot 才生效。

**Tech Stack:** Markdown 资产（`agent.md`、`SKILL.md`、README）、JSON MCP 配置、limbs `web-fetch` MCP、`scripts/deploy.sh`、`tests/smoke.sh`。

**Spec:** `docs/superpowers/specs/2026-12-17-researcher-fetch-many-design.md`

> **2026-12-17 11:00 上游变更：** limbs `2467557` 删除了 `--many-page-chars`、`--many-total-chars` 与全部分页/续读能力，改用共用的 `--page-chars`。本计划 Task 1 的参数、Task 3 第 4 步「按需续读」均已作废；当前实现以设计文档的「二、迭代说明 · 2」为准。

## Global Constraints

- 机器相关路径只写占位符 `__LIMBS_BIN__`、`__API_DIR__`；凭证只能通过 `env` 的 `${VAR}` 注入，不写进任何仓库文件。
- MCP 配置的 `isActive` 必须显式为 `true`；`command` 必须是渲染后的绝对路径，参数只写在 `args`。
- Skill 目录名与 frontmatter `name` 一致（`web-research`）；`web-search` 是生成文件，禁止手改。
- 抓取参数固定为：`--many-max-urls 20`、`--many-page-chars 6000`、`--many-total-chars 60000`、`--many-concurrency 5`、`--many-timeout 60`。
- Git：直接在 `master` 工作，不建分支、不建 worktree；**不执行 `git commit`/`git push`**，提交必须由用户明确要求。
- 重启 Groot 属于运行期动作，执行前必须得到用户确认。

## Review Focus

1. **10 个 URL 一次返回约 6 万字符**：模型上下文可能吃紧或回答被截断。由 Task 3 的预算约束与 Task 6 的真实对话回归覆盖（确认回答完整、来源齐全）。
2. **返回不是 JSON 而是三段式文本**：模型可能按 JSON 解析失败或漏读 `Failed`。由 Task 3 的返回格式小节逐字段写明覆盖。
3. **节号 `[n]` 是输入下标、失败位置空出**：模型可能把 `[3]` 当成「第 3 个成功页」而错配来源。由 Task 3 明确写「`n` 是 `urls` 数组下标」与 Task 6 的来源核对覆盖。
4. **全部候选被过滤导致 `urls` 为空**：会返回 `invalid_params` 错误信封，模型要能说清「没有可抓取链接」而不是编结论。由 Task 3 失败分支覆盖。
5. **`Failed` 里的 URL 被写进来源清单**：由 Task 2 约束与 Task 3 规则覆盖。

---

### Task 1: MCP 启动参数

**Files:**
- Modify: `researcher/mcp/web-fetch.json`

**Interfaces:**
- Produces: 运行目录 `$GROOT_HOME/agents/researcher/mcp/web-fetch.json` 的 `args` 含五个 `--many-*` 参数，供 Task 6 验证。

- [ ] **Step 1: 把 `args` 改为以下内容**

```json
"args": ["web-fetch", "--timeout", "15", "--cache-ttl", "300", "--many-max-urls", "20", "--many-page-chars", "6000", "--many-total-chars", "60000", "--many-concurrency", "5", "--many-timeout", "60"]
```

其余字段（`name`、`type`、`description`、`isActive`、`error_policy`、`command`）不动。

- [ ] **Step 2: 校验 JSON 与参数完整性**

Run:
```bash
jq empty researcher/mcp/web-fetch.json && \
jq -e '.args == ["web-fetch","--timeout","15","--cache-ttl","300","--many-max-urls","20","--many-page-chars","6000","--many-total-chars","60000","--many-concurrency","5","--many-timeout","60"]' researcher/mcp/web-fetch.json
```
Expected: 无输出、退出码 0。

---

### Task 2: `agent.md` 工具说明与约束

**Files:**
- Modify: `researcher/agent.md`

**Interfaces:**
- Consumes: Task 1 暴露的 `fetch_many` 工具（入参 `urls: string[]`）。
- Produces: 模型侧的工具使用策略，Task 3 的 Skill 流程与其一致。

- [ ] **Step 1: 替换「可用工具」为以下文本**

```markdown
# 可用工具

- `call_api`（`name="web_search"`）：通过 Groot 的 web-search 插件搜索网页，返回 `results` 列表（`title`、`url`、`snippet`、`resolved` 等）。
- `fetch_many`：一次传入多个 URL，服务端并发抓取，返回统计行、按输入序号排列的各页正文（front matter + Markdown）以及末尾的 `Failed` 清单。一次搜索得到的全部有效 URL 都放在同一次调用里。
- `fetch`：抓取单个网页正文，返回带 front matter 的 Markdown；只用于对个别页面用 `start_index` 接 `next_start` 续读。
```

- [ ] **Step 2: 替换「工作方式」为以下文本**

```markdown
# 工作方式

接到调研类问题，按 `web-research` Skill 的步骤执行：提炼关键词 → 搜索 → 整理候选 URL → 批量抓取 → 按需续读 → 整理 → 输出。一次搜索得到的 URL 一次交给 `fetch_many`，不要逐条调用 `fetch`。不要跳过抓取直接用搜索结果摘要作答。
```

- [ ] **Step 3: 替换「约束」为以下文本**

```markdown
# 约束

- 只依据实际抓取到的正文写结论；没抓到的内容不写，不使用模型记忆补充，不编造来源。
- `fetch_many` 在 `Failed` 里列出的 URL 没有正文，不计入来源；只在报告末尾列出未能抓取的 URL 与错误码。
- 工具调用失败会以 `error: true` 的工具结果返回（错误信封 `groot_tool_error`），本轮继续；按 `web-research` Skill 的失败分支处理，跳过失败页面或说明服务不可用，不要因为一条工具失败就终止整份回答。
- 跳过 `resolved:false` 的链接（Google 跳转壳，抓不到目标正文）。
- 搜索服务不可用或没有结果时如实告知，并说明可能的原因；不要用常识生成“答案”。
- 单次调研：搜索最多 2 次，每次搜索后对该次返回的全部有效 URL 调用一次 `fetch_many`（最多 2 次），检索与抓取一对一；`fetch` 续读最多 2 次、每次 8000 字；不把两次搜索的结果合并成一次抓取。
- 不做站内爬取，不抓 PDF、图片、Office 文档。
- 遇到互相矛盾的来源，并列呈现并分别标注，不擅自裁定。
```

- [ ] **Step 4: 确认旧的串行口径已清除**

Run:
```bash
! grep -n "单次调研最多抓 5 个页面" researcher/agent.md && \
! grep -n "每页最多 2 段" researcher/agent.md && \
grep -n "fetch_many" researcher/agent.md
```
Expected: 前两条无输出，最后一条匹配到 `fetch_many` 的说明行。

---

### Task 3: `web-research/SKILL.md` 流程

**Files:**
- Modify: `researcher/skills/web-research/SKILL.md`

**Interfaces:**
- Consumes: `fetch_many` 的入参 `urls`（string[]）与输出形态（统计行 + `[n]` 页 + `Failed`），`fetch` 的 `start_index` 续读。
- Produces: 模型可执行的七步流程，Task 6 的对话回归据此判断行为是否正确。

- [ ] **Step 1: 把 frontmatter 的 `description` 改为**

```yaml
description: 当用户要求调研、了解、对比某个主题，或需要联网查资料并给出带来源的答案时使用；先搜索网页，再一次性批量抓取正文，最后整理成带编号来源的报告。
```

- [ ] **Step 2: 替换第 2 节「搜索」的条目列表为**

```markdown
- `statusCode` 为 400：参数不合法（`query` 为空或 `num` 越界）。修正参数后最多重试一次，仍失败则按失败处理。
- `statusCode` 为 503：插件或上游不可用（Key 缺失/无效、限流、超时），不要重试，按失败处理。
- 其他非 200 或 `content` 是 `{"error":...}`：按失败处理。
- 解析 `content` 中的 `results`；`url` 为空的条目跳过。
- **丢弃 `resolved: false` 的条目**：那是 Google 跳转壳，抓取只会拿到验证页。
- 不做 URL 去重：同一 URL 重复出现时由 `fetch_many` 识别并在 `Failed` 中标 `duplicate`。
- 候选条目默认**全部抓取**（搜索实际返回 7~10 条）；只有超过 10 条时才截取前 10 条，保证单次抓取不超出总量预算。每条候选只抓一次，不重复抓取。
- 排序：官方文档、项目仓库、权威媒体在前，据此确定 `[n]` 编号；可以排除明显的聚合站与内容农场。是否与问题相关以正文为准：不因为标题或摘要看起来不相关就丢弃条目；只有整批结果都明显与问题无关时，才跳过该次抓取，并在回答里如实说明跳过原因。
- 工具调用预算：搜索最多 2 次，每次搜索对应一次 `fetch_many`（最多 2 次）；`fetch` 续读最多 2 次。
```

- [ ] **Step 3: 替换第 3 节「抓取正文」为第 3、4 节**

```markdown
## 3. 批量抓取

每次搜索得到的 URL 各自放进一次 `fetch_many` 调用，检索与抓取一对一：

```json
{"urls": ["<url1>", "<url2>", "..."]}
```

- 一次搜索 → 一次 `fetch_many`：把该次搜索的全部有效 URL 按顺序放进同一次调用。做了第二次搜索，就对第二次的结果再调用一次 `fetch_many`，不要把两次搜索的结果合并，也不要逐条调用 `fetch`。
- 返回是纯文本三段：统计行、成功页、`Failed` 列表。统计行形如 `Fetched 7 of 10 URLs (3 failed), 2 truncated.`。
- 每个成功页以 `[n] URL` 开头，**`n` 是本次调用 `urls` 数组的下标（从 1 起）**，失败位置的序号空出，与末尾 `Failed` 的编号一一对应。每次调用各自从 `[1]` 开始编号，跨调用不连续；报告里的来源编号按首次引用顺序重新分配。
- 页内 front matter 与 `fetch` 相同：`title`、`url`、`site`、`author`、`published`、`language`、`chars`、`total_chars`、`truncated`、`next_start`。
- 每页正文最多 6000 字符，单次总量最多 60000 字符，由服务端预算决定；不要尝试在调用里调整长度。
- `truncated: true` 的页可以在第 4 步续读；没截断的页已拿到全文。

## 4. 按需续读

只在关键事实缺失、且该页 `truncated: true` 时，对最多 2 个 URL 调用 `fetch`：

```json
{"url": "<url>", "max_length": 8000, "start_index": <next_start>}
```

- 每页只续读一段（8000 字）；信息够用就不续读。
- 续读结果并入该 URL 已有的来源编号，不新增编号。
- 同一 URL 在缓存有效期内续读不会重新下载，可以放心补读。
```

- [ ] **Step 4: 把第 4 节「整理」改为第 5 节，并在第 5 节「输出」的来源清单后补一段**

原文第 4、5 节正文保持不变，仅改标题序号；在第 5 节「发布日期取 front matter 的 `published`，没有就省略。页面被截断时在对应来源后注明“内容截断”。」之后追加：

```markdown
部分页面抓取失败时，在来源清单之后加一小节：

```markdown
## 未能抓取

- URL — 错误码
```

`Failed` 中的 URL 不出现在正文引用与来源清单里。
```

- [ ] **Step 5: 替换第 6 节「失败处理」为第 7 节**

```markdown
## 7. 失败处理

### 7.1 `fetch_many` 返回的 `Failed` 清单

单页失败不会让工具报错：正文正常返回，失败项列在末尾 `Failed`。按错误码处理：

| 错误码 | 处理 |
|--------|------|
| `http_status`、`timeout`、`network_error`、`too_many_redirects`、`unsupported_content_type`、`page_too_large`、`extraction_failed` | 永久失败，**不重试**，在报告末尾列出 |
| `invalid_url`、`unsafe_url` | 输入问题，不重试，跳过 |
| `duplicate` | 正文在首次出现的节号里，引用首次出现的编号 |
| `cancelled` | 调用被取消，结果不完整；基于已有内容作答，并说明抓取不完整 |

### 7.2 工具层错误

工具调用失败会返回一条 `error: true` 的工具结果：

```json
{"type": "groot_tool_error", "code": "tool_execution_error", "message": "...", "detail": "..."}
```

- `tool_execution_error` + `detail` 含 `invalid_params`：`urls` 为空数组（候选全被过滤）。告知用户「搜索结果中没有可抓取的有效链接」，不要产出结论。
- `tool_execution_error` + `detail` 含 `extraction_failed`：`fetch` 单页失败，跳过该页。
- `tool_execution_error` + `detail` 含 `timeout` / `network_error`：`fetch` 单页失败，最多重试一次，仍失败则跳过。
- `tool_timeout` / `tool_unavailable` / `tool_not_found`：工具层问题，不要重试，说明抓取服务不可用，不编造内容。
- `tool_arguments_invalid`：对照参数说明修正后最多再试一次。

### 7.3 整体情况

- 全部页面失败：只报告失败原因和尝试过的 URL，不产出结论。
- 部分页面失败：正常整理成功的页面，并在来源清单后列出未能抓取的 URL 与错误码。
- 搜索返回 400：修正关键词或 `num` 后最多重试一次。
- 搜索返回 503、超时或没有结果：告诉用户「搜索服务不可用/没有找到相关结果」，说明可能原因（插件未启动、API Key 无效、关键词过窄），给出调整建议；**不要用模型记忆编造答案或来源**。
- 无论失败多少条，都不要把整轮回答变成报错回显：能回答就回答，不能回答就说清缺什么。
```

- [ ] **Step 6: 确认旧流程已清除**

Run:
```bash
! grep -n "对每个 URL 调用" researcher/skills/web-research/SKILL.md && \
! grep -n "最多保留 5 个 URL" researcher/skills/web-research/SKILL.md && \
grep -c "fetch_many" researcher/skills/web-research/SKILL.md
```
Expected: 前两条无输出，最后一条 ≥ 3。

---

### Task 4: `researcher/README.md` 同步

**Files:**
- Modify: `researcher/README.md`

**Interfaces:**
- Consumes: Task 1~3 的最终参数与行为。
- Produces: 部署与验证说明，Task 6 按此执行。

- [ ] **Step 1: 更新第 3 节「包含的资产」中 `web-fetch` 一行**

```markdown
| MCP | `web-fetch` | `mcp/web-fetch.json`；`command` 同上，`args` 为 `web-fetch --timeout 15 --cache-ttl 300 --many-max-urls 20 --many-page-chars 6000 --many-total-chars 60000 --many-concurrency 5 --many-timeout 60` |
```

- [ ] **Step 2: 更新第 6 节①的成功判据**

原文 `成功：`api-proxy` 与 `web-fetch` 两条都**没有** `error` 字段，`tools_count` 均 ≥ 1。` 改为：

```markdown
成功：`api-proxy` 与 `web-fetch` 两条都**没有** `error` 字段；`api-proxy` 的 `tools_count` ≥ 1，`web-fetch` 的 `tools_count` ≥ 2（`fetch` 与 `fetch_many`）。
```

- [ ] **Step 3: 更新第 6 节②的成功判据**

把 `成功：工具里能看到 `call_api`（来自 api-proxy）与 `fetch`（来自 web-fetch）；Skill 清单里有 `web-research` 与 `web-search`。` 改为：

```markdown
成功：工具里能看到 `call_api`（来自 api-proxy）、`fetch` 与 `fetch_many`（来自 web-fetch）；Skill 清单里有 `web-research` 与 `web-search`。
```

- [ ] **Step 4: 在第 7 节常见故障表末尾追加两行**

```markdown
| `/web/tools` 里 web-fetch 只有 `fetch`、没有 `fetch_many` | limbs 版本早于 `fetch_many`（commit `7a2aae6`），或 Groot 未重启 | 重新构建 limbs 并把 `LIMBS_BIN` 指向新二进制，部署后重启 Groot |
| 调研回答来源只有 3~5 条，但搜索返回了 7~10 条 | `web-research` Skill 没有按批量路径执行 | 用第 6 节② 核对 Skill 版本；确认部署后重启了 Groot（`agent.md` 只在启动时读取） |
```

- [ ] **Step 5: 确认手册与配置一致**

Run:
```bash
grep -c "fetch_many" researcher/README.md && \
grep -q "many-timeout 60" researcher/README.md && echo OK
```
Expected: 计数 ≥ 4，输出 `OK`。

---

### Task 5: `docs/reference/limbs.md` 补充 `fetch_many`

**Files:**
- Modify: `docs/reference/limbs.md`（第 5 节）

**Interfaces:**
- Consumes: limbs README 7.5 节与 `mcps/webfetch` 实现（已核对）。
- Produces: 仓库内可查的上游能力记录。

- [ ] **Step 1: 在现有 `fetch` 说明之后追加以下内容**

```markdown
工具 `fetch_many(urls)` 一次并发抓取多个 URL，参数与输出：

- 输入只有 `urls`（string[]，非空）；每页长度、并发、总预算、整次时限全部来自启动参数。
- 启动参数：`--many-max-urls 20`（1~100）、`--many-page-chars 6000`（1000~50000）、`--many-total-chars 60000`（1000~1000000）、`--many-concurrency 5`（1~10）、`--many-timeout 0`（0~600 秒，0 为不限）。
- 每页额度：`clamp(max(total, 1000×n)/n, 1000, page_chars)`，短页余量按输入顺序补给被截断页。
- 输出是纯文本：统计行 + 按原始输入序号 `[n]` 排列的成功页（front matter 与 `fetch` 相同）+ 末尾 `Failed` 列表（URL 与错误码）。
- 失败项不置 `IsError`；只有 `urls` 为空数组才返回 `invalid_params`。重复 URL 只抓一次，其余标 `duplicate`。
- 与 `fetch` 共享响应缓存；`fetch_many` 结果不可续读，深读回到单 URL 的 `fetch` + `start_index`。
```

- [ ] **Step 2: 确认补充内容落地**

Run:
```bash
grep -n "fetch_many(urls)" docs/reference/limbs.md
```
Expected: 匹配到该行。

---

### Task 6: 部署与验证

**Files:**
- 无文件改动；执行部署、重启与验证。

**Interfaces:**
- Consumes: Task 1~5 的全部产物。

- [ ] **Step 1: 部署前静态校验**

```bash
jq empty researcher/mcp/web-fetch.json && \
scripts/deploy.sh --dry-run researcher | tee /tmp/deploy-dry.txt && \
! grep -q "README.md" /tmp/deploy-dry.txt
```
Expected: `jq` 无输出；dry-run 列出的变更里没有 `README.md`。

- [ ] **Step 2: 正式部署**

```bash
scripts/deploy.sh researcher apis
```
Expected: 输出 `已同步 apis` 与 `已部署 Agent: researcher`。

- [ ] **Step 3: 校验渲染结果**

```bash
jq -r '.args | join(" ")' ~/.groot/agents/researcher/mcp/web-fetch.json
```
Expected: `web-fetch --timeout 15 --cache-ttl 300 --many-max-urls 20 --many-page-chars 6000 --many-total-chars 60000 --many-concurrency 5 --many-timeout 60`（`LIMBS_BIN`、`API_DIR` 已渲染为绝对路径）。

- [ ] **Step 4: 重启 Groot（先向用户确认）**

重启方式以本机部署为准（`process_mode: supervised` 时重启监督进程）。向用户说明「MCP 配置与 `agent.md` 改动需要重启才生效」，得到确认后执行。

- [ ] **Step 5: 冒烟**

```bash
GROOT_API_KEY=<key> tests/smoke.sh researcher
```
Expected: 健康检查无 MCP `error`；API 层对话返回内容；无 `GROOT_SESSION` 时第 3 层显示「跳过」。

- [ ] **Step 6: 工具清单（有 Web 会话 Cookie 时）**

```bash
curl -s "$GROOT_URL/web/tools" -H "Cookie: <cookie>" -H "X-Agent-Name: researcher" | jq
```
Expected: web-fetch 组含 `fetch` 与 `fetch_many`。

- [ ] **Step 7: 真实对话回归**

```bash
curl -s "$GROOT_URL/chat/completions" -H "Authorization: Bearer <key>" -H "Content-Type: application/json" \
  -d '{"user":"manual-verify","agent_name":"researcher","messages":[{"role":"user","content":"limbs 的 web-fetch 支持哪些工具？给出处"}]}' | jq -r '.choices[0].message.content'
```
Expected: 中文报告，结论在前、来源编号齐全；工具轨迹中出现一次 `fetch_many` 且 `urls` 有多个条目。

- [ ] **Step 8: 汇报**

按实际结果汇报每一层（静态校验 / 部署 / 冒烟 / 工具清单 / 对话回归），跳过的层要写明跳过原因，不写成通过；不执行 `git commit`。

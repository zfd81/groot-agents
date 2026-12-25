# researcher Agent 设计

- 日期：2026-12-12
- 状态：草案（待用户批准）
- 前置依赖：`gplugins` 工程的 `web-search` 插件（契约见该工程 `_docs/superpowers/specs/2026-12-12-web-search-plugin-design.md`）

## 一、功能设计

### 1. 意图与为什么

用户提出一个主题或问题（例如"如何开发 agent"），需要一份基于公开网页的中文整理，并且能追溯每一条信息的来源。手工做这件事要重复"搜关键词 → 翻结果 → 逐页读 → 摘录 → 拼报告"。

`researcher` 把这个过程固化成一个 Agent：接到问题后先搜索，再抓取正文，最后整理成带编号来源的报告。搜索走 Groot 的 `web-search` Python 插件（Serper Key 由插件持有，不进入本仓库和模型上下文）；抓取走 limbs 的 `web-fetch` MCP；两者都通过 limbs 的 api-proxy / MCP 暴露给模型。

### 2. 目标

- 输入一个自然语言问题，输出中文报告：结论、详细说明、来源清单。
- 每条事实性陈述带 `[n]` 编号，来源清单给出标题、URL、站点，有发布日期时一并给出。
- 只依据实际抓取到的正文作答；抓不到就如实说明，不凭记忆补内容。
- 单次调研的抓取规模有上限：最多 5 个页面，每页最多 2 段、每段 8000 字，防止上下文失控。
- 搜索失败、抓取失败、零结果都有明确、可读的反馈。

### 3. 非目标 / 反目标

非目标：

- 不抓取搜索结果以外的链接，不做站内爬取、分页翻页。
- 不处理登录态、付费墙、PDF、图片、Office 文档。
- 不保存调研结果到文件，不做缓存、不做定时任务。
- 不封装除 `web-search` 以外的搜索服务。
- 不在本仓库实现或修改 `web-search` 插件（插件属于 `gplugins` 工程）。

反目标（即使能跑也算失败）：

- 用模型记忆、snippet 或常识补写"看起来合理"的结论。
- 把 `resolved: false` 的 Google 跳转壳链接当正文抓取，并把验证页当内容。
- 一次调研抓十几个页面导致上下文超限或回答被截断。
- 搜索接口挂了却编造答案。

### 4. 约束

- 资产格式遵守 `CLAUDE.md` 第四节：`agent.md` 非 groot Agent 的 `description` 必填；Skill 目录名与 `name` 一致；MCP `isActive` 显式 `true`。
- 机器相关值只写占位符：`__LIMBS_BIN__`、`__API_DIR__`、`__GROOT_URL__`、`__GROOT_API_KEY__`，由 `scripts/deploy.sh` 按 `gagents.yaml` 渲染。
- 凭证不进入仓库：`GROOT_API_KEY` 写在被 git 忽略的 `gagents.yaml`，部署时渲染进运行目录的 MCP 配置。
- `web-fetch` 不加 `--allow-private`，只抓公网页面。
- `web-search` 插件接口：`POST /plugins/web-search`，请求体 `{query, num, gl, hl}`，响应 `{query, results: [{position, title, url, snippet, resolved}]}`；`resolved:false` 表示该 URL 仍是 Google 跳转壳。
- `API_DIR` 是共享目录：目录内任一 API 的 `$${VAR}` 都会在 api-proxy 启动时校验，因此 researcher 与其它使用同一 `API_DIR` 的 Agent 都必须在自己的 MCP `env` 中提供 `GROOT_API_KEY`。

### 5. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| A. 单 Agent + 两个 MCP + 编排 Skill（选中） | 一个 `researcher` Agent，挂 api-proxy（搜索）与 web-fetch（抓取），一个手写 Skill 固定流程 | 结构最直接，无跨进程上下文，失败点最少；上下文上限靠抓取规模约束控制 |
| B. 主 Agent + 子 Agent 摘要 | 主 Agent 搜索，逐 URL 委派子 Agent 抓取摘要，再汇总 | 能读更多页面、上下文压力小；但要给子 Agent 再配一套 MCP，调用链更深、token 与延迟更高，当前需求规模用不上 |
| C. 加到默认 groot Agent | 不新建 Agent，直接在 `groot` 上挂 MCP 与 Skill | 省一个 Agent；但会污染所有默认对话，且 `groot` 现有 MCP 配置本身失效，排查面更大 |

选 A：需求是单轮"搜索→抓取→整理"，没有隔离上下文或专用模型的必要；流程复杂度用 Skill 表达，Agent 边界保持最小。

### 6. 设计

#### 6.1 组成

```
researcher/
├── agent.md                      # 角色、工具、输出要求、约束
├── mcp/
│   ├── api-proxy.json            # 搜索（web-search 插件）
│   └── web-fetch.json            # 抓取网页正文
└── skills/
    ├── web-research/SKILL.md     # 手写：调研流程与输出格式
    └── web-search/SKILL.md       # gen-skills 生成，禁止手改
apis/
└── web_search.json               # POST __GROOT_URL__/plugins/web-search
```

- Agent 名 `researcher`，`agents: []`（不主动委派；Groot 没有禁止被委派的配置，默认 Agent 仍可把任务转给它）。
- `model` 不写，使用 Web 设置里的默认对话模型。
- 两个 MCP 都使用 `__LIMBS_BIN__`，部署时渲染为绝对路径。

#### 6.2 `agent.md`

frontmatter：

```yaml
description: 联网调研助手：围绕一个问题搜索网页、抓取正文，输出带来源标注的中文报告
agents: []
```

正文包含四部分：

1. **角色**：联网调研助手，对"需要查资料"的问题负责。
2. **可用工具**：`call_api`（`name=web_search`）搜索；`fetch` 抓正文。
3. **工作方式**：指向 `web-research` Skill，不重复其中的步骤细节。
4. **输出与约束**：中文（用户用其他语言提问时跟随用户语言）；结论在前；每条事实带 `[n]`；只写抓到的内容；失败如实说明。

#### 6.3 API 定义 `apis/web_search.json`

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

说明：

- `__GROOT_URL__` 由部署脚本渲染（见 6.5），避免把本机地址写进仓库。
- 认证使用 Groot API Key（`/plugins/*` 与业务接口同一套验签），Key 从 MCP 的 `env` 注入，不进入模型上下文。
- 参数默认值与插件默认值一致；模型只需传 `query`。
- 搜索接口由插件保证"必要时把壳链接换成真实 URL"，Agent 侧不重复做 resolve。

#### 6.4 MCP 配置

`researcher/mcp/api-proxy.json`：

```json
{
  "name": "api-proxy",
  "type": "stdio",
  "description": "HTTP API 代理 MCP（web-search 插件）",
  "isActive": true,
  "error_policy": "report",
  "command": "__LIMBS_BIN__",
  "args": ["api-proxy", "--api-dir", "__API_DIR__"],
  "env": {"GROOT_API_KEY": "__GROOT_API_KEY__"}
}
```

`researcher/mcp/web-fetch.json`：

```json
{
  "name": "web-fetch",
  "type": "stdio",
  "description": "网页正文抓取 MCP",
  "isActive": true,
  "error_policy": "report",
  "command": "__LIMBS_BIN__",
  "args": ["web-fetch", "--timeout", "15", "--cache-ttl", "300"]
}
```

- `error_policy` 显式写 `report`（Groot ≥ commit `4a45b9a` 支持，默认值也是 `report`）：MCP 工具失败以 `error: true` 的工具结果返回，内容为 `{"type":"groot_tool_error","code":"...","message":"...","detail":"..."}`，本轮继续；写显式值是为了不依赖平台默认值，升级降级时行为可预期。另一个可选值 `abort` 会在工具失败时终止整轮，本 Agent 不使用。
- 错误信封的 `code` 取值：`tool_execution_error`（工具执行失败，如 `extraction_failed`、`timeout`、`network_error`）、`tool_timeout`、`tool_unavailable`、`tool_not_found`、`tool_arguments_invalid`。Skill 按 `code` 分派跳过/重试/放弃，见 6.6。

- `GROOT_API_KEY` 用部署渲染而不是 `${GROOT_API_KEY}`：本机 Groot 由终端启动，进程环境不保证带这个变量；渲染后 MCP 启动即可用，缺失时部署预检直接中止。
- `api-proxy` 启动时只校验 `$${GROOT_API_KEY}` 已设置且非空，不校验 Key 是否被 Groot 接受：Key 缺失时 MCP 启动失败并在日志/健康信息里报错；Key 无效但非空时 MCP 正常启动，`call_api` 调用返回 401。

#### 6.5 部署脚本改动

现状：`scripts/deploy.sh` 只对 `<agent>/mcp/*.json` 做占位符预检与渲染，`apis/` 原样同步。

改动：把 `apis/*.json` 也纳入同一套预检与渲染——先对仓库源文件预检（缺变量则中止），rsync 到 `$API_DIR` 后对目标文件渲染。`apis/` 是全局共享目录，渲染后的本机地址只存在于 `~/.groot/api`，仓库源文件保持占位符。

这样 `apis/web_search.json` 中的 `__GROOT_URL__` 可以复用 `gagents.yaml` 现有的 `GROOT_URL`，不需要新增配置项，也不需要在 Groot 进程环境里额外设置变量。

#### 6.6 Skill

`skills/web-search/SKILL.md`：由 `gen-skills` 从 API 定义生成（skill 名 = `web-search`），说明参数表与调用示例，禁止手改。由于 `apis/web_search.json` 的 URL 含部署占位符，生成统一走 `scripts/gen-skills.sh <agent>`：脚本先把占位符渲染到临时目录，再调用 `limbs api-proxy gen-skills`，生成物不含 URL。

`skills/web-research/SKILL.md`：手写编排流程，`description` 写"什么时候必须用"：

1. **提炼检索**：把问题转成 1~2 个搜索关键词，保留专有名词原文；必要时追加一次搜索（不重复搜索同一组词）。
2. **搜索**：`call_api` 调 `web_search`，`num=10`。
3. **筛选**：丢弃 `resolved:false`；优先官方文档、教程、权威媒体；跳过聚合站、灌水论坛、重复域名；最多保留 5 个 URL。
4. **抓取**：逐个 `fetch(url, max_length=8000)`；`truncated:true` 且关键信息缺失时用上一段的 `next_start` 作为 `start_index` 再取一段，每页最多 2 段。
   工具调用预算：搜索最多 2 次、抓取最多 10 段，接近 Groot 默认 20 轮 ReAct 上限时用已有内容收尾。
5. **整理**：只写抓到的内容；冲突说法并列并分别标注；来源编号按首次引用顺序。
6. **输出**：`## 结论`（3~6 条，带 `[n]`）、`## 详细说明`、`## 来源`（`[n] 标题 — URL（站点，发布日期）`）。
7. **失败分支**（MCP 错误以 `groot_tool_error` 工具结果返回，本轮不终止）：
   - 搜索 400（`query` 为空、`num` 越界）→ 修正参数后最多重试一次；
   - 搜索 503（Key 无效、限流、上游超时）→ 不重试，如实说明"搜索服务不可用"；
   - 搜索无结果 → 如实说明，给调整建议，不编造；
   - 单页解析失败（`detail` 含 `skip this URL` / `extraction_failed`）→ 直接跳过，不重试；
   - 单页超时/网络错误（`detail` 含 `timeout` / `network_error`）→ 最多重试一次，仍失败则跳过；
   - `tool_arguments_invalid` → 对照参数说明修正后重试一次；`tool_timeout` / `tool_unavailable` / `tool_not_found` → 不盲目重试，按服务不可用处理；
   - 全部页面抓取失败 → 只报告失败原因，不基于 snippet 写结论；
   - 部分失败 → 正常整理，来源后注明未抓取到的页面。

#### 6.7 失败与降级

| 情况 | 表现 |
|------|------|
| 插件未安装/未启动 | `call_api` 报 `request_failed` 或 503；Agent 告知"搜索服务不可用" |
| `GROOT_API_KEY` 缺失 | api-proxy MCP 启动失败，日志报错；Agent 没有 `call_api` 工具 |
| `GROOT_API_KEY` 无效 | MCP 正常启动，`call_api` 调用返回 401 `api_error`；Agent 告知搜索服务不可用 |
| 搜索 0 结果 | 如实说明，建议换关键词 |
| 某页抓取失败 | 跳过该页，继续其余页面，来源后注明 |
| 全部抓取失败 | 只报告失败，不产出结论 |
| 新版 Groot 的 MCP 错误策略 | 两个 MCP 显式 `error_policy: "report"`：工具失败不终止整轮，模型收到 `groot_tool_error` 信封后按 Skill 分派处理；旧版 Groot（无该字段）`isError` 会直接终止，但当前运行实例已升级，不再适配旧版 |

#### 6.8 验证计划

可自动化的部分（脚本/JSON）：

- `jq empty` 校验 `apis/web_search.json`、两个 MCP 配置。
- `tests/deploy-render.sh`：在临时目录构造最小仓库，验证 `apis/` 与 `mcp/` 的占位符都被渲染、缺变量时预检中止。（新增测试，TDD）
- `tests/web-search-api.sh`：按插件 README 的用例验收 `/plugins/web-search`（成功 200、`num` 越界 400、空 `query` 400、无 Key 401），需要 `GROOT_API_KEY`，缺失时明确跳过。
- `scripts/deploy.sh researcher apis` 部署后：
  - `/web/health` 只报告默认 Agent `groot` 的 MCP，**看不到 `researcher`**；且 `groot` 现有两条 MCP 因历史路径失效本就报错，不能作为 `researcher` 的验收依据。
  - `researcher` 的 MCP 状态用两种方式核对：Groot 启动日志中 `researcher` 无 MCP 加载错误；有 `GROOT_SESSION` 时用 `GET /web/tools` + `X-Agent-Name: researcher`，确认 `api-proxy` 与 `web-fetch` 各 1 个工具。
  - `tests/smoke.sh researcher` 的健康层可能因 `groot` 的既有问题失败，需在记录中区分。

需要真实环境的对话回归（当前受阻）：

- 依赖 `gplugins` 的 `web-search` 插件实现、链接进 `~/.groot/plugins`、Groot 重启；
- 依赖 `gagents.yaml` 里有有效 `GROOT_API_KEY`；
- 通过前不宣称端到端完成。

## 二、迭代说明

本次为新增，仓库当前没有任何 Agent。

新增文件：

- `apis/web_search.json`
- `researcher/agent.md`
- `researcher/mcp/api-proxy.json`
- `researcher/mcp/web-fetch.json`
- `researcher/skills/web-research/SKILL.md`
- `researcher/skills/web-search/SKILL.md`（gen-skills 生成）
- `tests/deploy-render.sh`

修改文件：

- `scripts/deploy.sh`：`apis/*.json` 纳入占位符预检与渲染（原先只处理 `mcp/*.json`）。
- `gagents.yaml` / `gagents.yaml.example`：`GROOT_API_KEY` 从"可选"改为"researcher 部署必需"，模板补一行说明。
- `docs/reference/environment.md`：记录 `gplugins` 的 `web-search` 插件依赖与当前状态（只有设计、未实现）。

依赖与边界：

- 插件属于 `gplugins` 工程，本仓库只消费其 HTTP 契约；插件不可用时 Agent 能启动、能报错，但不能完成搜索。
- 端到端对话验证依赖插件落地，未完成前只做静态校验与 MCP 连接层验证。
- 评审修正：`agents: []` 只表示不主动委派，不能阻止被委派；`GROOT_API_KEY` 无效不会导致 MCP 启动失败，而是调用时 401；`/web/health` 只报告默认 Agent，`researcher` 的 MCP 状态改用启动日志与 `/web/tools`（需 Cookie）核对。

### 第二次迭代：适配 Groot 的 MCP 错误处理策略

背景：旧版 Groot 把任何 MCP `isError` 当致命错误，`web-fetch` 对个别页面返回 `extraction_failed` 会直接终止整轮对话，Agent/Skill 无法兜底。Groot 升级到 commit `4a45b9a` 后新增 `error_policy` 与 `groot_tool_error` 信封，默认 `report`。

调整：

- `researcher/mcp/api-proxy.json`、`researcher/mcp/web-fetch.json`：显式增加 `"error_policy": "report"`，不依赖平台默认值。
- `researcher/agent.md`：约束补一条——工具失败会以 `error: true` 的工具结果返回，本轮继续，按 Skill 失败分支处理，不因单条工具失败终止回答。
- `researcher/skills/web-research/SKILL.md` 第 6 节：失败分支改为按 `groot_tool_error` 的 `code` 分派（`tool_execution_error` + `detail` 含 `skip this URL`/`extraction_failed` 直接跳过；`timeout`/`network_error` 重试一次；`tool_arguments_invalid` 修正后重试一次；`tool_timeout`/`tool_unavailable`/`tool_not_found` 按服务不可用处理）；明确“失败不中断整轮”。
- 验证记录：抓取 YouTube（需 JS 渲染）返回 `extraction_failed`，对话正常完成、Agent 说明原因且未编造内容。MCP 配置改动需重启 Groot 生效。

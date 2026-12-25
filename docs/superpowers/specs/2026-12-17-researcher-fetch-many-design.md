# researcher 批量抓取（fetch_many）设计

- 日期：2026-12-17
- 状态：已实施
- 范围：`researcher` Agent 的抓取方式、`mcp/web-fetch.json` 启动参数、`web-research` Skill 流程、`agent.md` 工具说明、`researcher/README.md` 与 `docs/reference/limbs.md`
- 上游依据：limbs `2467557`（2026-12-17 11:00，`dist/limbs` 10:43 构建）与 `docs/superpowers/specs/2026-12-17-web-fetch-design.md`

## 一、功能设计

### 1. 意图与为什么

researcher 的用途是：拿到一个问题后搜索网页、读正文、输出带来源标注的中文报告。一次搜索返回 7~10 条 URL（见 5.1 实测），逐条调用 `fetch` 意味着每份报告要 7~10 次工具往返，抓取阶段成为整轮耗时的主体。

`fetch_many` 接收 URL 数组，在 limbs 进程内以固定并发抓取，按输入顺序把各页正文拼成一份结果返回。researcher 把一次搜索得到的全部有效 URL 作为一批交给它，抓取环节从「N 次往返」变成「1 次往返」。

### 2. 目标

- 每次搜索的抓取通过**一次** `fetch_many` 调用完成，入参是该次搜索得到的全部有效 URL；检索与抓取一对一，做第二次搜索时再调用一次。
- 每页正文上限由服务端 `--page-chars 12000` 决定，模型不逐次调整长度、并发和额度。
- 页面超过 12000 字时接受截断：limbs 已不提供分页，报告按已有正文作答并注明「内容截断」。
- 抓取失败以 `fetch_many` 返回的 `Failed` 清单为唯一信息来源：列出 URL 与错误码，不重试，不当作已读来源。
- 报告的来源标注、输出格式、失败处理口径与既有 `web-research` 流程一致。

### 3. 非目标

- 不修改 `web-search` 插件，不改变搜索条数与 `num` 语义（上游 Serper 决定实际条数）。
- 不做站内爬取、分页翻页，不做 URL 内容去重之外的加工。
- 不抓 PDF、图片、Office 文档、音视频，不处理登录态与付费墙。
- 不新增 MCP，不修改 limbs 源码与行为。
- 不把 `fetch_many` 的单页失败当工具错误处理；它返回的 `Failed` 属于正常结果。

### 4. 反目标（即使功能可用也算失败）

- 一次调研的内容撑爆上下文，导致回答被截断：需要控制搜索次数与每页上限。
- 搜索回了 10 条，只读 5 条就下结论，或凭 `snippet` 补写没读到的内容。
- `Failed` 清单里的 URL 出现在来源列表里，或报告声称「已读过」实际没抓到的页面。
- 对失败 URL 反复重试，把轮次耗在永久性失败上。
- 同一批 URL 拆成多次调用，退化为串行抓取。

### 5. 约束

#### 5.1 搜索返回条数（2026-12-17 实测）

直接调用本机 `POST /plugins/web-search`：

| 查询 | `num` | 实际返回 |
|------|-------|----------|
| `python asyncio tutorial` | 10 / 20 / 30 | 9 / 9 / 9 条 |
| `AI agent 开发框架 对比`（`gl=cn`, `hl=zh-CN`） | 20 | 10 条 |
| `rust async runtime tokio` | 20 | 7 条 |

插件把 `num` 原样传给 Serper，不做本地截断；`num` 提高到 20、30 不增加条数，上游单次通常给 7~10 条。`resolved:false`（Google 跳转壳）在上述查询中均为 0，插件会先尝试自行解析。

结论：Skill 保持 `num: 10`；单次调研的候选 URL 数量即搜索实际返回的 7~10 条。

#### 5.2 `fetch_many` 能力边界（limbs `2467557`，已用新二进制实测）

- 入参只有 `urls`；每页长度、并发、整次时限都来自启动参数。
- 输出是纯文本三段式：统计行、按原始输入序号 `[n]` 排列的成功页、末尾 `Failed` 列表。
- 失败位置序号空出；失败项带错误码，工具本身不置 `IsError`。
- 重复 URL（含仅追踪参数不同）只抓一次，第二次起在 `Failed` 中标注 `duplicate`。
- 每页正文由 `--page-chars`（默认 12000）封顶，**长度不随 URL 数变化，没有总量参数**；10 个 URL 时单次上限约为 10 × page-chars。
- **不提供分页/续读**：`fetch` 的 `max_length`、`start_index` 已移除，两个工具的 front matter 都不再有 `next_start`；需要更多正文只能调大 `--page-chars`。
- `fetch` 与 `fetch_many` 共享响应缓存（`--cache-ttl 300`）。
- 旧版参数 `--many-page-chars`、`--many-total-chars` 已删除，保留会导致 web-fetch 以 `unknown flag` 启动失败。

#### 5.3 资产格式

遵守 `CLAUDE.md` 第四、五节：MCP 配置只写 `__LIMBS_BIN__` 占位符；`isActive` 显式 `true`；修改 `mcp/*.json` 后重启 Groot 生效；Skill 目录名与 `name` 一致。

### 6. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| **A. 搜索结果全量入批 + 单页上限 12000（选中）** | 有效 URL 全部（7~10 条）一次传给 `fetch_many`，每页最多 12000 字 | 抓取 1 次往返；不再靠标题摘要丢弃一半来源；长页仍可能截断，但截断比例显著低于 6000 |
| B. 保持每页 6000，靠多次调用补齐 | 分两批抓取 | 每批额度不共享，往返变多；上游已无续读，补齐只能靠 `fetch` 重读，而 `fetch` 同样只有 6000 |
| C. 每页 30000 | 单次可拿更完整的超长文档 | 10 个 URL 最坏 30 万字符，deepseek-v4.1-flash 的上下文放不下两次搜索 |

选 A，单页上限取 12000：这是 limbs 的默认值，新版每页额度独立、上限可到 100000。10 个 URL 最坏 12 万字符，仍能覆盖多数技术文档；再高会显著增加每次调用的上下文占用。

### 7. 设计

#### 7.1 MCP 启动参数

`researcher/mcp/web-fetch.json` 的 `args`：

```json
["web-fetch", "--timeout", "15", "--cache-ttl", "300", "--page-chars", "12000",
 "--many-max-urls", "20", "--many-concurrency", "5", "--many-timeout", "60"]
```

- `--page-chars 12000`：`fetch` 与 `fetch_many` 共用的单页上限，范围 1000~100000。
- `--many-max-urls 20`、`--many-concurrency 5`、`--many-timeout 60` 按用户指定写入。
- `--many-timeout 60`：10 个 URL、并发 5 的最坏耗时是 2 轮 × 15 秒 = 30 秒，60 秒留出一倍余量；个别站点挂起时到点返回已完成页面，其余进 `Failed`。
- `--timeout 15`、`--cache-ttl 300` 保持不变。

#### 7.2 `web-research` 流程

1. **提炼检索词**：1~2 组关键词，保留专有名词原文，时间/站点限制写进关键词。
2. **搜索**：`call_api` 调 `web_search`，`num: 10`；400 修正重试一次、503 不重试。
   - 解析 `results`；丢弃 `url` 为空与 `resolved:false` 的条目。
   - 不在模型侧去重：重复 URL 由 `fetch_many` 识别，并在 `Failed` 中标 `duplicate`。
   - 候选默认全部抓取（实测 7~10 条）；超过 10 条时只取前 10 条。
   - 排序：官方文档、项目仓库、权威媒体在前，`[n]` 编号据此确定；不因标题或摘要看起来不相关而丢弃条目，是否相关以正文为准；只有整批结果都明显与问题无关时才跳过该次抓取，并如实说明。
3. **批量抓取**：每次搜索后把该次得到的全部候选 URL 按顺序放入一次 `fetch_many`；检索与抓取一对一，第二次搜索后另起一次调用：

   ```json
   {"urls": ["<url1>", "<url2>", "..."]}
   ```

   - 两次搜索的结果不合并成一次调用，也不逐条调用 `fetch`。
   - 返回以统计行开头（`Fetched X of N URLs (Y failed), Z truncated.`）。
   - 成功页节号 `[n]` 是本次调用输入数组的下标（1 起），失败位置空出；每次调用各自从 `[1]` 开始，报告来源编号按首次引用重新分配。
   - 每页 front matter：`title`、`url`、`site`、`author`、`published`、`language`、`chars`、`total_chars`、`truncated`。
   - `truncated: true` 表示尾部内容未返回，且无续读手段；按已有正文作答，来源后注明「内容截断」。
   - 读完 `Failed` 清单后再整理，明确哪些 URL 没有正文。
4. **整理**：只写抓到的正文；`snippet` 只用于挑页面；冲突并列标注；编号按首次引用分配。
5. **输出**：结论 / 详细说明 / 来源；部分页面失败时在来源清单后附「未能抓取」小节，列 URL 与错误码。
6. **失败处理**：
   - `Failed` 中的单项失败（`http_status`、`timeout`、`network_error`、`too_many_redirects`、`unsupported_content_type`、`page_too_large`、`extraction_failed`、`invalid_url`、`unsafe_url`）：永久失败，**不重试**，如实标注。
   - `duplicate`：正文在首次出现的节号里，不重复计入来源。
   - `cancelled`：客户端断开导致调用取消，说明抓取不完整，基于已有内容作答或不作答。
   - 工具层错误（`error: true` 信封）：`invalid_params` 表示 `urls` 为空数组（候选全被过滤），报告「搜索结果中没有可抓取的有效链接」；`tool_timeout` / `tool_unavailable` / `tool_not_found` / `tool_arguments_invalid` 说明抓取服务不可用或参数写错，如实告知，不编造内容。
   - 全部失败：只报告失败原因与尝试过的 URL，不产出结论。
   - 搜索失败：400 修正一次、503 不重试、零结果如实告知。

工具调用预算：搜索最多 2 次，每次搜索对应一次 `fetch_many`（最多 2 次）。

#### 7.3 `agent.md`

- 「可用工具」为三条：`call_api`（搜索）、`fetch_many`（批量抓取，调研主用）、`fetch`（用户直接给单个链接时使用）。
- 「工作方式」指向 `web-research` 的六步，明确「一次搜索的 URL 一次交给 `fetch_many`，不要逐条 `fetch`」。
- 约束：搜索 ≤2 次、每次搜索一次 `fetch_many`；每页 12000 字封顶、截断不续读；`Failed` 中的 URL 不计入来源；跳过 `resolved:false`。

#### 7.4 预算与上下文

| 项 | 上限 |
|----|------|
| 每页正文 | 12000 字符（不随 URL 数变化） |
| 单次 `fetch_many`（10 个 URL） | ≤120000 字符 |
| 两次搜索 | ≤240000 字符 |
| 工具往返 | 每次搜索 1 次 `fetch_many`（≤2 次）+ ≤2 次搜索 |
| 单次 `fetch_many` 时限 | 60 秒，到点返回已完成部分 |

默认模型 `deepseek-v4.1-flash`；12 万字符的英文正文约 3 万 token、中文约 8 万 token。两次搜索最坏 24 万字符，因此在多数配置下仍可能吃紧，Skill 规定第二次搜索只在前一次不足以回答时使用，并换角度或语言。

#### 7.5 手册与参考文档

- `researcher/README.md`：MCP 一节的 `args`、工具清单、验证预期与排错（含旧参数 `unknown flag`）同步。
- `docs/reference/limbs.md` 第 5 节：记录两个工具的新签名、`--page-chars`、取消分页与旧参数删除。

### 8. 验证

1. `jq empty` 校验 `researcher/mcp/web-fetch.json`。
2. `scripts/deploy.sh --dry-run researcher` 的 rsync 清单不含 `README.md`；随后正式部署。
3. 重启 Groot（需要用户确认；MCP 配置改动必须重启）。
4. `tests/smoke.sh researcher`：健康检查无 MCP `error`；有 `GROOT_API_KEY` 时跑一次真实对话。
5. 有 `GROOT_SESSION` 时核对 `/web/tools`（`X-Agent-Name: researcher`）：web-fetch 组包含 `fetch` 与 `fetch_many`；`fetch` 的入参只有 `url`。
6. 真实对话回归：提一个调研问题，确认工具轨迹为「每次搜索一次 `fetch_many`」、来源带编号、截断页面标注「内容截断」、失败 URL 只出现在「未能抓取」。
7. 无凭证时只做第 1、2 步与静态检查，并明确哪一层被跳过。

## 二、迭代说明

### 1. 变更清单

| 文件 | 变更 |
|------|------|
| `researcher/mcp/web-fetch.json` | `args` 改为 `--page-chars 12000 --many-max-urls 20 --many-concurrency 5 --many-timeout 60`；删除已不存在的 `--many-page-chars`、`--many-total-chars` |
| `researcher/agent.md` | 工具说明区分 `fetch_many`（调研主用）与 `fetch`（单个链接）；删除续读；约束改为每页 12000 截断不续读 |
| `researcher/skills/web-research/SKILL.md` | 删除「按需续读」一节；抓取步骤写明页面可截断且无续读；失败处理去掉续读分支 |
| `researcher/README.md` | `args`、流程描述、排错项同步；补旧参数 `unknown flag` 与「内容截断」两条 |
| `docs/reference/limbs.md` | 第 5 节改为新版工具签名与参数，记录分页移除与旧参数删除 |

### 2. 与上一版（同日早先实施）的差异

| 维度 | 上一版 | 本版 |
|------|--------|------|
| 单页上限 | 6000（`--many-page-chars` + 60000 总量均分） | 12000（共用 `--page-chars`，无总量参数） |
| 续读 | `fetch` + `start_index=next_start`，≤2 次 | 上游已移除分页，无法续读 |
| `fetch` 用途 | 续读 | 用户直接给单个链接时使用 |
| 单次抓取上限 | 60000 字符 | 10 个 URL 时 120000 字符 |
| 两次搜索上限 | 136000 字符 | 240000 字符 |

上游 `2467557`（2026-12-17 11:00）删除分页并重命名参数，是本版改动的直接原因；旧配置若原样重启，web-fetch 会以 `unknown flag` 启动失败。

### 3. 部署与生效

- `agent.md`、`mcp/*.json` 改动需要重启 Groot；`skills/` 实时扫描，部署后立即生效。
- 部署命令：`scripts/deploy.sh researcher`。
- 重启属于运行期动作，执行前向用户确认。

### 4. 回滚

- 恢复 `researcher/mcp/web-fetch.json`、`agent.md`、`web-research/SKILL.md` 到本版之前的状态，重新部署并重启 Groot。
- 回滚到上一版需要 limbs 同时回退到 `7a2aae6`，否则旧参数无法启动。

### 5. 已知限制

- 单次工具结果 3~15 万字符，取决于页面长度；两次搜索的上限会超出上下文，第二次搜索只应在前一次不足时使用。
- 页面超过 12000 字时内容被截断且无法补齐；调大 `--page-chars` 会增加每次调用的上下文占用。
- 搜索条数受 Serper 上游限制，无法通过 `num` 扩大候选池。

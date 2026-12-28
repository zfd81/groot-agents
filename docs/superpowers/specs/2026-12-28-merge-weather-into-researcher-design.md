# 合并 weather 与 researcher 为联网查询助手 设计文档

日期：2026-12-28

## 意图与原因

`weather` 与 `researcher` 的联网能力走的是同一套机制：两者各挂一份 `mcp/api-proxy.json`，
指向同一个 limbs `api-proxy` 和同一个全局 `API_DIR`，都把 `GROOT_API_KEY`、`WEATHERAPI_KEY`
写进 MCP `env`；真正的区别只是 `agent.md` 与 Skill（天气编排 vs 网页调研编排）。后续还要加机票搜索等
互联网 API 能力，如果每种能力一个 Agent，每加一项都要复制 `mcp/`、写一份 `README.md`、部署，
并在 `oryx` 的委派名单里追加对象。工作区已有"一个 Agent 多个 Skill"的先例（`office-worker` 的
`make-word`/`make-excel`/`make-pdf`，`oryx` 的三个技能），因此把天气能力作为 Skill 并入
`researcher`，把 `researcher` 升级为通用的"联网查询助手"，新增互联网 API 能力只需加 `apis/*.json`
+ 生成 Skill + 一个手写流程 Skill + `agent.md` 一行路由。

## 目标

1. 删除独立 `weather` Agent，天气查询能力保留（`weather_search` / `weather_current` /
   `weather_forecast` + `weather-query` 编排 Skill 原样可用）。
2. `researcher` 升级为联网查询助手：按问题类型在 `weather-query`、`web-research` 之间选择，
   未来机票类 Skill 同理接入。
3. `oryx` 的委派名单去掉 `weather`，`oryx` 委派天气/调研仍都可完成。
4. 同步更新 `researcher/README.md`（并入原 `weather/README.md` 内容）与 `oryx/README.md`。

## 非目标

- 不改 `apis/*.json` 定义，不改 API 行为、参数、错误语义。
- 不改 `weather-query` 与 `web-research` 两个编排 Skill 的流程细则，不改 `web-fetch` 配置。
- 不新增 MCP、不新增占位符、不新增配置变量。
- 不引入"大而全"的单一 agent.md（天气/调研细则继续留在各自 Skill）。
- 不自动执行 git commit 以外的发布动作；部署后重启 Groot 由用户执行。

## 方案比较

- **方案 A（采用）：weather 并入 researcher，保留 `researcher` 名称。** 复用现有目录与部署链，
  `oryx` 只改委派名单；能力隔离从"Agent 目录"下沉到"Skill 路由"，与工作区既有做法一致。
- **方案 B：不合并，每种能力一个 Agent。** 隔离干净但每加一项都要复制 mcp、写 README、部署、
  改 `oryx` 委派名单，维护成本随能力线性增长。
- **方案 C：合并成一个把所有规则写进 agent.md 的大 Agent。** 不推荐：agent.md 持续膨胀，
  与工作区"规则进 Skill"的契约冲突。

改名取舍：合并后的 Agent 保留 `researcher` 名称，避免 `oryx` 委派名、部署目录、历史文档大面积
改动；`description` 与手册标题改为"联网查询助手"。

## 设计细节

### agent.md（researcher）

- frontmatter `description` 改为联网查询助手：查天气/查预报、联网调研并输出带来源的报告；
  `agents: []` 保持不变。
- `# 角色`：联网查询助手；按问题类型加载对应 Skill，不自行编造数据。
- `# 可用工具`：`call_api`（天气接口 + `web_search`）、`fetch_many`/`fetch`（网页正文）。
- `# 工作方式`（路由）：天气/气温/预报 → `weather-query` Skill；调研/资料/来源 → `web-research`
  Skill；不在网关能力范围（历史天气、登录页、PDF 等）时如实说明。
- 保留公共约束：语言跟随用户、只用实际返回的数据、工具失败以 `groot_tool_error` 返回时本轮继续、
  不把原始 JSON 倒给用户；天气的字段/单位/地点写法细则已在 `weather-query` Skill 内，
  `web-research` 的引用与来源细则留在该 Skill 内，不在 agent.md 重复。

### skills（researcher）

- 迁入 `weather/skills/weather-query/SKILL.md`（手写，内容不变）。
- 用 `./ga gen-skills researcher weather_search weather_current weather_forecast web_search`
  重新生成 4 个 api-proxy Skill（生成物不手改），与现有 `weather-*/` 生成物一致。
- 最终 Skill 集合：`web-research`、`web-search`、`weather-query`、`weather-search`、
  `weather-current`、`weather-forecast`。

### mcp（researcher）

无需改动：`api-proxy.json` 已带 `GROOT_API_KEY` + `WEATHERAPI_KEY`，`web-fetch.json` 保留。

### oryx

- `oryx/agent.md`：`agents: [office-worker, researcher]`；正文其他内容不变。
- `oryx/README.md`：委派说明、示例、依赖表、故障表里的 `weather` 改为 `researcher`（天气查询由
  `researcher` 承担）；示例问句保留。
- `oryx/skills/` 无 `weather` 引用，不改。

### 删除 weather 与文档

- `./ga remove weather --yes` 删除 `weather/` 目录；全局 `apis/weather_*.json` 保留（仍被
  `researcher` 使用）。
- `researcher/README.md`：标题与第 1 节改为联网查询助手（调研 + 天气两类场景与范围限制）；
  第 3 节资产表补 4 个天气 Skill 与 3 个天气 API；第 4 节配置不变；第 5 节部署不变；
  第 6 节验证加天气对话；第 7 节故障表并入天气相关行（凭证无效、地名消歧、`truncated`、
  429、Skill 未加载）。

### 实施顺序

1. 写 `researcher/agent.md`、迁入 `weather-query`、重新生成 Skill。
2. 更新 `oryx/agent.md` 与 `oryx/README.md`。
3. `./ga check researcher oryx`。
4. `./ga deploy researcher apis`；`./ga remove weather --yes`；提醒用户重启 Groot。
5. `./ga smoke researcher`；真实对话回归：天气查询、联网调研、`oryx` 委派天气各一次；
   确认英文提问跟随英文。
6. 更新 `researcher/README.md`（或先更新再校验，`./ga check` 含手册检查）。

## 验证

- `./ga check researcher oryx` 通过。
- `./ga deploy researcher apis` 成功；`./ga remove weather --yes` 后 `weather/` 不存在。
- `./ga smoke researcher` 输出如实记录（缺凭证的层标跳过，不算通过）。
- 真实对话：
  - `researcher`："北京现在天气怎么样？" → 结论 + 具体数据，调用 `weather_current`。
  - `researcher`："用一句话说明 limbs 是什么，并给出处" → 带 `[n]` 来源的报告。
  - `oryx`："What is the weather in Beijing tomorrow?" → 委派 `researcher`，英文回答。
- `oryx/README.md`、`researcher/README.md` 与资产一致，无 `weather` 残留委派引用。

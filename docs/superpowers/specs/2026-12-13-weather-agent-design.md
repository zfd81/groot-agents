# weather Agent 设计

- 日期：2026-12-13
- 状态：草案（待用户批准）
- 外部依赖：WeatherAPI（<https://www.weatherapi.com/docs/>），凭证由本机 `gagents.yaml` 提供

## 一、功能设计

### 1. 意图与为什么

用户想知道某个地点的天气：现在冷不冷、要不要带伞、明天和未来几天怎么变化。手工查要打开网站、输地名、挑对城市（同名区县很多）、再自己归纳。

`weather` 把这套流程固化成 Agent：接到天气问题后确认地点，再查实况或预报，最后用中文归纳出与问题相关的数据。数据来自 WeatherAPI 的公开 HTTP 接口，通过 limbs 的 api-proxy 封装成 MCP 工具供模型调用；API Key 由 MCP 的 `env` 注入，不进入模型上下文。

### 2. 目标

- 支持任意地点：城市名（中英文）、区县名、坐标、邮编；地名有歧义时先搜索确认，不猜城市。
- 回答两类问题：**当前实况**（温度、体感、天气现象、湿度、风、气压、能见度、UV）与**未来 1–3 天预报**（逐日最高/最低温、天气、降水概率、日出日落）。
- 默认中文回答，标注数据所在地点与当地观测/预报时间，单位默认公制。
- 只依据接口返回的数据作答；接口报错、地名无匹配、服务不可用时如实说明。
- 单次回答的接口响应可控：实况与搜索为 KB 级，预报上限 3 天。

### 3. 非目标 / 反目标

非目标：

- 不做历史天气、未来 14–300 天预报、天文、海洋、分钟级降雨、空气质量与天气预警。
- 不做订阅、推送、定时任务，不保存查询结果。
- 不实现 WeatherAPI 的 SDK 或插件；只消费其 HTTP 接口。
- 不回答与天气无关的问题（可以说明职责范围，交给默认 Agent）。

反目标（即使能跑也算失败）：

- 地名歧义时（如"朝阳区"返回安徽的朝阳）直接按错误城市回答。
- 接口失败或无匹配时用模型记忆补一个"看起来合理"的温度或预报。
- 把 50KB+ 的预报 JSON 原样倒给用户。
- 预报请求超过 3 天，导致响应超大或截断。

### 4. 约束

资产格式：

- 遵守 `CLAUDE.md` 第四节：`agent.md` 的 `description` 必填；Skill 目录名与 frontmatter `name` 一致；MCP `isActive` 显式 `true`；同一 Agent 内 MCP `name` 唯一。
- 机器相关值只写占位符：`__LIMBS_BIN__`、`__API_DIR__`、`__GROOT_API_KEY__`、`__WEATHERAPI_KEY__`，由 `scripts/deploy.sh` 按 `gagents.yaml` 渲染。
- 凭证不进入仓库：`WEATHERAPI_KEY` 写入本机 `gagents.yaml`（已 git 忽略），仓库只出现占位符。

WeatherAPI 实测事实（2026-12-13，使用用户提供的 Key）：

| 项目 | 事实 |
|------|------|
| Base URL | `https://api.weatherapi.com/v1`，全部 GET |
| 鉴权 | 查询参数 `key`，可由 limbs `api_key` + `position: query` 注入 |
| 端点 | `current.json`、`forecast.json`、`search.json` |
| `q` 取值 | 城市名（中英文均可）、`纬度,经度`、邮编；实测 `北京`、`Shanghai`、`39.9042,116.4074`、`94107` 均可用 |
| `lang=zh` | 天气描述返回简体中文（如"晴天"），`location.country` 等也本地化 |
| 响应体积 | current ≈ 0.9KB；search ≈ 0.15KB；forecast 3 天 ≈ 57KB、1 天 ≈ 19KB |
| `days` | 1–14 均可用（该 Key 套餐支持）；本项目只使用 1–3 |
| 错误 | 无效 Key → HTTP 401 `{"error":{"code":2006,...}}`；current/forecast 地名无匹配 → HTTP 400 `code 1006`；search 无匹配 → HTTP 200 + 空数组 `[]`；`q` 缺失 → HTTP 400 `code 1003` |
| 歧义 | 实测 `q=朝阳区` 命中安徽"朝阳"，必须用 `search.json` 确认 `country/region/坐标` |

limbs api-proxy 行为：

- 非 2xx 响应返回 `isError: true`，错误码 `api_error`，消息形如 `API returned HTTP 400: {"error":...}`；网络失败为 `request_failed`。
- 默认响应截断阈值 51200 字节，截断后 JSON 不再合法；预报必须调大 `maxResponseSize`。
- `API_DIR` 是全局共享目录，limbs 启动时对目录内**所有** API 配置执行环境变量校验：任一 `$${VAR}` 未设置或为空，整个 api-proxy 启动失败。因此：
  - 现有 `researcher/mcp/api-proxy.json` 必须同步补上 `WEATHERAPI_KEY`，否则 weather API 部署后 researcher 的 api-proxy 会无法启动（用户已确认采用此方案）。
  - 指向同一目录的其它 api-proxy（如将来修复的 `groot` 自身配置）也需要同时提供 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`。
- API 定义只在 MCP 启动时读取；新增/修改 API 后必须重启 Groot。

### 5. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| A. 实况 + 预报 + 地名搜索（选中） | 3 个 API：`weather_search`、`weather_current`、`weather_forecast`；1 个手写编排 Skill | 覆盖日常天气问答的全部场景；search 只多 0.15KB，解决实测到的歧义；预报限 3 天控制上下文 |
| B. 只封装实况 + 预报 | 2 个 API | 少一个工具；但区县名/同名城市会查错地点，无法自纠 |
| C. 全家桶 | 再加历史、未来、天文、预警、海洋等 | 超出"查询天气"的目标；工具越多模型选错概率越大，历史/天文响应也大 |

选 A：用一个极小的 search 接口换取地名正确性，是本需求里收益最高的部分；预报限制 3 天是上下文成本与免费套餐上限的折中。

### 6. 设计

#### 6.1 组成

```
weather/
├── agent.md                         # 角色、工具、输出要求、约束
├── mcp/
│   └── api-proxy.json               # WeatherAPI 代理
└── skills/
    ├── weather-query/SKILL.md       # 手写：编排流程与输出格式
    ├── weather-search/SKILL.md      # gen-skills 生成，禁止手改
    ├── weather-current/SKILL.md     # gen-skills 生成，禁止手改
    └── weather-forecast/SKILL.md    # gen-skills 生成，禁止手改
apis/
├── weather_search.json
├── weather_current.json
└── weather_forecast.json
tests/
└── weatherapi.sh                    # 接口验收脚本
```

- Agent 名 `weather`，`agents: []`（不主动委派），`model` 不写，使用默认对话模型。
- 部署目标 `~/.groot/agents/weather/`；该运行目录当前不存在（旧配置已被用户清理），部署直接新建。

#### 6.2 `agent.md`

frontmatter：

```yaml
description: 天气查询助手：查任意地点的当前实况与未来三天预报，中文回答并标注数据时间
agents: []
```

正文四部分：

1. **角色**：天气查询助手，只处理天气类问题。
2. **可用工具**：`call_api`，三个 API——`weather_search` 确认地名、`weather_current` 查实况、`weather_forecast` 查预报。
3. **工作方式**：指向 `weather-query` Skill，不重复步骤细节。
4. **输出与约束**：中文；先给结论；标注地点与数据时间；只写接口返回的数据；工具失败按 `groot_tool_error` 信封处理，不终止整轮、不编造。

#### 6.3 API 定义

`apis/weather_search.json`：

```json
{
  "name": "weather_search",
  "description": "用 WeatherAPI 搜索城市，返回候选地点（name、region、country、lat、lon、url）。地名可能有歧义（区县名、同名城市、外文译名）时先调用，用国家/省份与坐标确认目标地点。q 必填且非空；无匹配时返回 HTTP 200 与空数组 []（不是错误）；q 为空返回 400。",
  "url": "https://api.weatherapi.com/v1/search.json?q=${q}",
  "method": "GET",
  "auth": {"type": "api_key", "key": "key", "value": "$${WEATHERAPI_KEY}", "position": "query"},
  "timeout": 15,
  "maxResponseSize": 16384,
  "parameters": [
    {"name": "q", "type": "string", "required": true, "description": "城市名、区县名或坐标（纬度,经度），支持中文、英文与拼音，如 北京、Shanghai、39.9,116.4"}
  ]
}
```

`apis/weather_current.json`：

```json
{
  "name": "weather_current",
  "description": "查询指定地点的当前实况：温度、体感、天气现象、湿度、风、气压、能见度、UV，返回 location 与 current。适合回答“现在/今天此刻”的天气。q 无效返回 400，Key 无效返回 401。",
  "url": "https://api.weatherapi.com/v1/current.json?q=${q}&aqi=no&lang=${lang}",
  "method": "GET",
  "auth": {"type": "api_key", "key": "key", "value": "$${WEATHERAPI_KEY}", "position": "query"},
  "timeout": 15,
  "maxResponseSize": 16384,
  "parameters": [
    {"name": "q", "type": "string", "required": true, "description": "地点：城市名（中英文）、坐标（纬度,经度）或邮编"},
    {"name": "lang", "type": "string", "default": "zh", "description": "天气描述语言代码，默认 zh（简体中文），英文用 en"}
  ]
}
```

`apis/weather_forecast.json`：

```json
{
  "name": "weather_forecast",
  "description": "查询指定地点未来 1-3 天的预报：每日最高/最低温、天气、降水概率、日出日落与逐小时数据，返回 location、current、forecast。响应较大（3 天约 57KB），只取与问题相关的日期。days 只能取 1-3；q 无效返回 400，Key 无效返回 401。",
  "url": "https://api.weatherapi.com/v1/forecast.json?q=${q}&days=${days}&aqi=no&alerts=no&lang=${lang}",
  "method": "GET",
  "auth": {"type": "api_key", "key": "key", "value": "$${WEATHERAPI_KEY}", "position": "query"},
  "timeout": 15,
  "maxResponseSize": 196608,
  "parameters": [
    {"name": "q", "type": "string", "required": true, "description": "地点：城市名（中英文）、坐标（纬度,经度）或邮编"},
    {"name": "days", "type": "integer", "default": 3, "description": "预报天数，只取 1-3，默认 3；按问题需要取最小天数（问明天用 2，问今天用 1 或改用 weather_current）"},
    {"name": "lang", "type": "string", "default": "zh", "description": "天气描述语言代码，默认 zh（简体中文），英文用 en"}
  ]
}
```

说明：

- `key` 由 auth 以查询参数注入；`$${WEATHERAPI_KEY}` 在每次调用时读取 MCP 进程环境。
- `aqi=no`、`alerts=no` 减小响应并避免引入未设计的内容。
- 预报 `maxResponseSize` 设为 196608 字节：3 天约 57KB 留足余量，正常调用不会截断。
- `days` 是 integer 且有默认值，URL 自带查询串里的参数因此满足 limbs 的启动校验。
- limbs 不支持参数 min/max，`days` 的 1–3 上限由 `weather-query` Skill 与 API 描述约束（用户已确认接受提示词级约束）；模型越界时接口仍会返回数据，因此 Skill 必须明确"超过 3 天如实说明"。

#### 6.4 MCP 配置 `weather/mcp/api-proxy.json`

```json
{
  "name": "api-proxy",
  "type": "stdio",
  "description": "HTTP API 代理 MCP（WeatherAPI）",
  "isActive": true,
  "error_policy": "report",
  "command": "__LIMBS_BIN__",
  "args": ["api-proxy", "--api-dir", "__API_DIR__"],
  "env": {
    "GROOT_API_KEY": "__GROOT_API_KEY__",
    "WEATHERAPI_KEY": "__WEATHERAPI_KEY__"
  }
}
```

- `GROOT_API_KEY` 不是天气查询所需，而是共享 `API_DIR` 里 `web_search.json` 的启动校验要求，缺失会导致整个 api-proxy 无法启动。
- 两个值都用部署渲染而不是 `${VAR}`：Groot 不一定在带这些变量的终端里启动；缺失时部署预检直接中止。
- `error_policy: "report"`：工具失败以 `groot_tool_error` 信封返回，本轮继续，由 Skill 决定重试或放弃。

同时修改 `researcher/mcp/api-proxy.json` 的 `env`：

```json
"env": {"GROOT_API_KEY": "__GROOT_API_KEY__", "WEATHERAPI_KEY": "__WEATHERAPI_KEY__"}
```

两个 Agent 的 api-proxy 都指向同一个 `API_DIR`，必须各自满足目录内所有 API 的环境变量要求；`researcher` 不新增任何天气工具以外的行为，天气 API 对它可见但不生成对应 Skill。

#### 6.5 Skill

`skills/weather-query/SKILL.md`（手写）步骤：

1. **解析问题**：提取地点与时间范围（现在 / 今天 / 明天 / 未来几天 / 具体日期）。
2. **确认地点**：
   - 地名明确且唯一（如"北京""上海""New York"）→ 直接查询；
   - 区县名、同名城市、译名不确定、返回 400 无匹配 → 先调 `weather_search`，用 `country`/`region` 与坐标挑选；search 返回空数组或候选与用户语境不符时请用户补充省份/国家或坐标，仍不唯一时向用户确认。
3. **选接口**：
   - 问"现在/此刻/今天现在" → `weather_current`；
   - 问未来（明天、周末、未来 N 天，N ≤ 3）→ `weather_forecast`，`days` 取覆盖目标日期的最小值（明天=2，后天=3）；
   - 问题超出 3 天 → 如实说明只支持 3 天预报。
4. **提取字段**：只读与问题相关的字段；实况取 `current.*`（`last_updated`、`temp_c`、`feelslike_c`、`condition.text`、`humidity`、`wind_kph`/`wind_dir`、`pressure_mb`、`vis_km`、`uv`）；预报取 `forecast.forecastday[].day`（`maxtemp_c`、`mintemp_c`、`condition.text`、`daily_chance_of_rain`/`daily_chance_of_snow`）与 `astro`（`sunrise`、`sunset`）、按 `date` 选择目标日期。
5. **输出**：
   - 开头一句结论（如"北京现在晴，-5°C，体感更冷"）；
   - 实况用列表，预报按日期用表格或列表；
   - 地点写"城市（省份/国家）"，时间用 `location.localtime` 并注明 `tz_id`；
   - 单位默认公制（°C、km/h、km）；用户明确要华氏/英里时改用 `temp_f`、`wind_mph`、`vis_miles` 并标注；
   - 不贴原始 JSON；用户要求时才给关键片段。
6. **失败分支**（MCP 错误以 `groot_tool_error` 工具结果返回，本轮不终止）：
   - `weather_search` 返回空数组 `[]` → 不是错误，不重复搜索同一地名，请用户补充省份/国家或坐标；
   - `api_error` 且消息含 `No matching location found`（HTTP 400）→ 用 `weather_search` 换名/坐标重试一次，仍无匹配则请用户提供更具体地点，不猜；
   - `api_error` 且消息含 `API key is invalid`（HTTP 401）→ 告知天气服务凭证失效，不重试；
   - `api_error` 且 HTTP 429 → 说明接口限流，稍后再试，不编造；
   - `request_failed`（网络/超时）→ 重试一次，仍失败按服务不可用处理；
   - `tool_arguments_invalid` → 对照参数表修正后重试一次；
   - `tool_timeout` / `tool_unavailable` / `tool_not_found` → 不盲目重试，按服务不可用处理；
   - 返回 `truncated: true` → 说明数据不完整，建议改用更小 `days` 或 `weather_current`；
   - 任何失败都不得用记忆补天气数据。

`skills/weather-search|current|forecast/SKILL.md`：由 `scripts/gen-skills.sh` 从 API 定义生成，含参数表与调用示例，禁止手改。

现有 `gen-skills.sh` 会把 `apis/` 下全部 API 生成到目标 Agent（包括 `web_search`），会给 weather 带进一个网页搜索 Skill。为此扩展脚本用法：

```
scripts/gen-skills.sh <agent> [api_name...]
```

- 不带 API 名：保持现状，生成全部 API 的 Skill。
- 带 API 名：只渲染并生成列出的 API；未列出的不生成，也不删除目标目录里已有的 Skill。
- weather 使用 `scripts/gen-skills.sh weather weather_search weather_current weather_forecast`，确保 Skill 集合恰好是设计中的 4 个。

#### 6.6 部署与运行目录

1. 本机 `gagents.yaml` 增加 `WEATHERAPI_KEY`（值由用户提供，仅本机）；模板 `gagents.yaml.example` 增加同名空行与说明。
2. `scripts/gen-skills.sh weather weather_search weather_current weather_forecast`：渲染占位符到临时目录后只生成这 3 个 Skill。
3. `scripts/deploy.sh weather researcher apis`：同步两个 Agent 与 API，渲染 `__LIMBS_BIN__`、`__API_DIR__`、`__GROOT_API_KEY__`、`__WEATHERAPI_KEY__`。researcher 必须一起部署，否则其 api-proxy 会因缺少 `WEATHERAPI_KEY` 启动失败。
4. 运行目录中的旧 `weather` 目录已被用户清理，部署直接新建；不再有旧 `get-weather` Skill 需要删除。
5. 重启 Groot 后生效（MCP 配置与 `agent.md` 只在启动时读取）。

`scripts/deploy.sh` 无需修改；`scripts/gen-skills.sh` 增加可选的 API 名过滤参数，不改变原有调用方式。

#### 6.7 失败与降级

| 情况 | 表现 |
|------|------|
| `WEATHERAPI_KEY` 缺失 | 部署预检中止；若绕过部署直接启动，api-proxy 启动失败，Agent 无 `call_api` |
| API Key 无效 | MCP 正常启动；调用返回 `api_error`（HTTP 401），Agent 告知凭证失效 |
| 地名无匹配 | current/forecast 返回 400 `No matching location found`；search 返回 200 + 空数组。Agent 先 search 再请用户确认，不猜地点 |
| 歧义地名 | search 返回多个候选；Agent 按国家/省份选择或向用户确认 |
| 天气服务不可用 | `request_failed` / 429 / 5xx；Agent 如实说明，不编造 |
| 预报响应异常大 | `truncated: true`；Agent 说明数据不完整并建议更小范围 |

#### 6.8 验证计划

静态与自动化：

- `jq empty` 校验 3 个 `apis/*.json` 与 `weather/mcp/api-proxy.json`。
- `tests/weatherapi.sh`（新增）：直接验收 WeatherAPI 接口——`current` 200 且含 `current.temp_c`；`forecast days=3` 200 且 `forecastday` 长度为 3；`search` 200 且为非空数组、无匹配时 200 且为空数组；无效 Key 返回 401 `code 2006`；current 无效地名返回 400 `code 1006`。Key 从 `WEATHERAPI_KEY` 环境变量或 `gagents.yaml` 读取，缺失时明确跳过。
- `tests/gen-skills-filter.sh`（新增）：在临时仓库里构造多个 API 定义，验证带 API 名调用时只生成列出的 Skill、不带参数时保持全量生成（需要可执行的 `LIMBS_BIN`，缺失时跳过）。
- `tests/deploy-render.sh` 已覆盖通用占位符渲染，无需改动；部署后核对运行目录中 `WEATHERAPI_KEY` 已渲染且未残留 `__`。

运行期（需要重启 Groot，执行前征得用户确认）：

- `/web/health` 只报告默认 Agent `groot`，其两条既有 MCP 仍指向失效路径，不能作为 `weather` 的验收依据。
- `weather` 的 MCP 状态用 Groot 启动日志核对（无 `weather` 相关 ERROR）与 `GET /web/tools` + `X-Agent-Name: weather`（需 `GROOT_SESSION`）：`api-proxy` 应报告 1 个工具 `call_api`。
- `researcher` 的 api-proxy 在同一个 `API_DIR` 下也必须正常启动（日志中 tools=1），验证补 Key 后没有引入回归。
- `GET /web/skills` + `X-Agent-Name: weather`：应恰好列出 `weather-query`、`weather-search`、`weather-current`、`weather-forecast`，没有 `get-weather`、没有 `web-search`。
- 真实对话回归：
  1. "北京现在天气怎么样" → 调用 `weather_current`，回答含温度与天气现象；
  2. "上海未来三天天气" → 调用 `weather_forecast`（days=3），按日期给出最高/最低温；
  3. "朝阳区天气" → 先 `weather_search` 消歧，再查询用户确认的地点；
  4. "纽约下周天气" → 如实说明只支持 3 天预报，不编造。
- `tests/smoke.sh weather` 的健康层会因 `groot` 的既有 MCP 问题失败，记录时须与 `weather` 自身状态区分。

## 二、迭代说明

本次新增 weather Agent，仓库此前只有 `researcher`。

新增文件：

- `docs/superpowers/specs/2026-12-13-weather-agent-design.md`（本文档）
- `apis/weather_search.json`、`apis/weather_current.json`、`apis/weather_forecast.json`
- `weather/agent.md`
- `weather/mcp/api-proxy.json`
- `weather/skills/weather-query/SKILL.md`（手写）
- `weather/skills/weather-search|current|forecast/SKILL.md`（gen-skills 生成）
- `tests/weatherapi.sh`
- `tests/gen-skills-filter.sh`

修改文件：

- `researcher/mcp/api-proxy.json`：`env` 增加 `WEATHERAPI_KEY`。两个 Agent 共享 `API_DIR`，缺少该变量的 api-proxy 会整体启动失败（用户已确认）。
- `scripts/gen-skills.sh`：增加可选的 API 名过滤参数，避免 `web_search` 被生成到 weather Agent。
- `gagents.yaml`（本机，不提交）：新增 `WEATHERAPI_KEY`。
- `gagents.yaml.example`：新增 `WEATHERAPI_KEY` 的占位与说明。

运行目录变更（部署后）：

- 新建 `~/.groot/agents/weather/`（原运行目录已被用户清理，无旧 Skill 需要删除）。
- 覆盖 `~/.groot/agents/researcher/mcp/api-proxy.json`（补 `WEATHERAPI_KEY`）。

不受影响：

- `researcher` 的 Skill 与对话行为；其 MCP 配置仅补一个环境变量以适配共享 `API_DIR`。
- `apis/` 中新增的 3 个 API 会随 `deploy.sh apis` 同步到共享 `API_DIR`，对 `researcher` 可见，但其 Skill 不引导使用。
- `scripts/deploy.sh` 无需修改。

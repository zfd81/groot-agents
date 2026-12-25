# weather Agent 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增 `weather` Agent：通过 limbs api-proxy 把 WeatherAPI 的实况、预报与地名搜索封装成 `call_api` 工具，用中文回答任意地点的天气问题。

**Architecture:** 一个 Agent 目录 `weather/`，挂一个 `api-proxy` MCP；`apis/` 新增 3 个 API 定义（`weather_search` / `weather_current` / `weather_forecast`）；手写 `weather-query` Skill 编排"消歧 → 选接口 → 提取 → 输出"；`gen-skills.sh` 增加可选 API 名过滤，避免把 `web_search` 的 Skill 带进 weather；`researcher` 的 MCP `env` 补 `WEATHERAPI_KEY` 以适配共享 `API_DIR`。

**Tech Stack:** Groot Agent 资产（Markdown + JSON）、limbs（api-proxy / gen-skills）、Bash、jq、curl。

**Spec:** `docs/superpowers/specs/2026-12-13-weather-agent-design.md`

## Global Constraints

- Agent 名 `weather`，符合 `^[A-Za-z][A-Za-z0-9_-]{0,30}$`，不为 `groot`；`description` 必填非空。
- Agent 目录结构固定：`agent.md`、`mcp/<name>.json`、`skills/<name>/SKILL.md`（Skill 只扫一级子目录）；Skill 目录名与 frontmatter `name` 一致。
- `mcp/*.json` 的 `isActive` 显式 `true`；`command` 写 `__LIMBS_BIN__`，`--api-dir` 写 `__API_DIR__`；仓库文件不出现机器路径。
- 凭证只来自被 git 忽略的 `gagents.yaml`（`__WEATHERAPI_KEY__`、`__GROOT_API_KEY__` 渲染）；仓库、日志、文档不写密钥。
- 所有新增/修改 JSON 必须 `jq empty` 通过；`apis/*.json` 的 `description` 非空且 ≤1024 字符。
- `weather_forecast` 的 `maxResponseSize` 为 `196608`，`days` 只取 1–3（默认 3），上限靠 Skill 与 API 描述约束。
- 预报、实况、搜索的 `lang` 默认 `zh`；`aqi=no`、`alerts=no`。
- 共享 `API_DIR`：weather 与 researcher 的 api-proxy 都必须同时提供 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`，否则任一 Agent 的 api-proxy 整体启动失败。
- 本项目直接在 `master` 工作区开发，**禁止建分支/worktree，禁止自动 commit**；每个任务结束不提交，勾选计划即可。
- 重启 Groot 前必须征得用户同意；运行期验证需要 `GROOT_API_KEY`，`/web/tools`、`/web/skills` 需要 `GROOT_SESSION`，缺失时明确记为跳过。

## Review Focus

1. 歧义地名（实测 `q=朝阳区` 命中安徽"朝阳"）→ Task 4 的 Skill 要求先 `weather_search` 消歧；Task 6 用"朝阳区天气"回归。
2. 无效 Key（HTTP 401 `API key is invalid`）时不得编造温度、不得循环重试 → Task 4 失败分支；Task 5 接口验收覆盖 401。
3. 3 天预报约 57KB，不能被默认 51200 字节截断 → Task 2 的 `maxResponseSize` 与实测体积核对。
4. `days` 越界只能靠提示词约束 → Task 4 Skill 明确 1–3 与"超过 3 天如实说明"；Task 6 回归"下周天气"。
5. 共享 `API_DIR` 缺 `WEATHERAPI_KEY` 会让 researcher 的 api-proxy 一起挂掉 → Task 3 同步修改 researcher 的 `env`；Task 6 核对两个 Agent 的 MCP 日志。

---

### Task 1: `gen-skills.sh` 增加可选 API 名过滤

**Files:**
- Modify: `scripts/gen-skills.sh`
- Test: `tests/gen-skills-filter.sh`（新建）

**Interfaces:**
- Consumes: 现有 `gagents_load_config`（`scripts/lib.sh`）、`$LIMBS_BIN api-proxy gen-skills`。
- Produces: `scripts/gen-skills.sh <agent> [api_name...]`——不带 API 名时生成 `apis/` 全部 API 的 Skill（原行为）；带 API 名时只生成列出的 API。未知 API 名以非零退出。

- [ ] **Step 1: 写失败测试**

创建 `tests/gen-skills-filter.sh`：

```bash
#!/usr/bin/env bash
# 验证 scripts/gen-skills.sh 的 API 名过滤参数。
# 需要可执行的 LIMBS_BIN；缺失时跳过。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT/scripts/lib.sh"

SLIMBS="${LIMBS_BIN:-}"
if [[ -z "$SLIMBS" && -f "$ROOT/gagents.yaml" ]]; then
  gagents_load_config "$ROOT/gagents.yaml" || exit 1
  SLIMBS="${LIMBS_BIN:-}"
fi
if [[ ! -x "$SLIMBS" ]]; then
  echo "跳过：LIMBS_BIN 不存在或不可执行"
  exit 0
fi

case_dir="$(mktemp -d)"
trap 'rm -rf "$case_dir"' EXIT
repo="$case_dir/repo"
mkdir -p "$repo/scripts" "$repo/apis" "$repo/demo1" "$repo/demo2"
cp "$ROOT/scripts/gen-skills.sh" "$ROOT/scripts/lib.sh" "$repo/scripts/"
printf -- '---\ndescription: demo\n---\n\ndemo\n' > "$repo/demo1/agent.md"
cp "$repo/demo1/agent.md" "$repo/demo2/agent.md"
cat > "$repo/apis/a.json" <<'JSON'
{"name": "api_a", "description": "demo api a", "url": "https://example.com/a"}
JSON
cat > "$repo/apis/b.json" <<'JSON'
{"name": "api_b", "description": "demo api b", "url": "https://example.com/b"}
JSON
cat > "$repo/gagents.yaml" <<YAML
LIMBS_BIN: "$SLIMBS"
YAML

fail=0
# 1. 带过滤：只生成 api-a
"$repo/scripts/gen-skills.sh" demo1 api_a >/dev/null
[[ -f "$repo/demo1/skills/api-a/SKILL.md" ]] || { echo "FAIL: 未生成 api-a" >&2; fail=1; }
[[ ! -e "$repo/demo1/skills/api-b" ]] || { echo "FAIL: 过滤未生效，生成了 api-b" >&2; fail=1; }

# 2. 不带过滤：保持全量生成
"$repo/scripts/gen-skills.sh" demo2 >/dev/null
[[ -f "$repo/demo2/skills/api-a/SKILL.md" ]] || { echo "FAIL: 全量模式缺 api-a" >&2; fail=1; }
[[ -f "$repo/demo2/skills/api-b/SKILL.md" ]] || { echo "FAIL: 全量模式缺 api-b" >&2; fail=1; }

# 3. 未知 API 名：非零退出
if "$repo/scripts/gen-skills.sh" demo1 no_such_api >/dev/null 2>&1; then
  echo "FAIL: 未知 API 名未报错" >&2; fail=1
fi

if (( fail )); then
  echo "结果: 失败" >&2
  exit 1
fi
echo "结果: 通过"
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash tests/gen-skills-filter.sh`
Expected: FAIL，输出 `FAIL: 过滤未生效，生成了 api-b`（或未生成 api-a），退出码 1。

- [ ] **Step 3: 实现过滤参数**

修改 `scripts/gen-skills.sh`：

1. 脚本头注释的用法行改为 `# 用法：scripts/gen-skills.sh <agent> [api_name...]`。
2. 参数解析改为：

```bash
AGENT="${1:-}"
shift || true
FILTER=("$@")
```

3. 在遍历 `files` 的循环内、渲染占位符之前加入过滤：

```bash
if (( ${#FILTER[@]} > 0 )); then
  api_name="$(jq -r '.name // empty' "$f")"
  matched=0
  for want in "${FILTER[@]}"; do
    [[ "$api_name" == "$want" ]] && matched=1
  done
  (( matched )) || continue
fi
```

4. 循环结束后统计实际复制到临时目录的文件数；为 0 时输出 `没有匹配的 API: ${FILTER[*]}` 并以非零退出：

```bash
shopt -s nullglob
copied=("$tmp"/*.json)
if (( ${#copied[@]} == 0 )); then
  echo "没有匹配的 API: ${FILTER[*]}" >&2
  exit 1
fi
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash tests/gen-skills-filter.sh`
Expected: `结果: 通过`，退出码 0。

- [ ] **Step 5: 回归现有调用方式**

Run: `bash -n scripts/gen-skills.sh && echo syntax-ok`
Expected: `syntax-ok`。

不提交（本项目禁止自动 commit）。

---

### Task 2: 三个 WeatherAPI 定义

**Files:**
- Create: `apis/weather_search.json`
- Create: `apis/weather_current.json`
- Create: `apis/weather_forecast.json`

**Interfaces:**
- Produces: `call_api` 可调用的 API 名与参数：
  - `weather_search(q)`；`weather_current(q, lang=zh)`；`weather_forecast(q, days=3, lang=zh)`。
  - 鉴权为查询参数 `key`，值来自 `$${WEATHERAPI_KEY}`。

- [ ] **Step 1: 写 `apis/weather_search.json`**

```json
{
  "name": "weather_search",
  "description": "用 WeatherAPI 搜索城市，返回候选地点（name、region、country、lat、lon、url）。地名可能有歧义（区县名、同名城市、外文译名）时先调用，用国家/省份与坐标确认目标地点。q 必填且非空；无匹配返回 400。",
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

- [ ] **Step 2: 写 `apis/weather_current.json`**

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

- [ ] **Step 3: 写 `apis/weather_forecast.json`**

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

- [ ] **Step 4: 静态校验**

Run:

```bash
jq empty apis/weather_search.json apis/weather_current.json apis/weather_forecast.json && echo json-ok
for f in apis/weather_search.json apis/weather_current.json apis/weather_forecast.json; do
  printf '%s: desc=%s\n' "$f" "$(jq -r '.description | length' "$f")"
done
```

Expected: `json-ok`；三个 `desc` 均 ≤1024 且 >0。

Run:

```bash
jq -r '[.parameters[] | select(.required and .default != null)] | length' apis/weather_*.json
```

Expected: 每行 `0`（`required` 与 `default` 不同时出现）。

不提交。

---

### Task 3: Agent 定义与两个 MCP 配置

**Files:**
- Create: `weather/agent.md`
- Create: `weather/mcp/api-proxy.json`
- Modify: `researcher/mcp/api-proxy.json`

**Interfaces:**
- Consumes: Task 2 的 API 名。
- Produces: 可被部署脚本识别的 `weather/` Agent 目录；两个 api-proxy 的 `env` 都含 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`。

- [ ] **Step 1: 写 `weather/agent.md`**

```markdown
---
description: 天气查询助手：查任意地点的当前实况与未来三天预报，中文回答并标注数据时间
agents: []
---

# 角色

你是天气查询助手。用户询问某个地点的天气时，你负责确认地点、查询实况或预报，并给出基于接口数据的中文回答。

# 可用工具

- `call_api`（`name="weather_search"`）：搜索城市，确认有歧义的地名。
- `call_api`（`name="weather_current"`）：查询当前实况天气。
- `call_api`（`name="weather_forecast"`）：查询未来 1–3 天预报。

# 工作方式

按 `weather-query` Skill 执行：解析地点与时间 → 必要时消歧 → 选择接口 → 提取字段 → 输出。不要在没确认地点的情况下猜城市。

# 输出要求

- 默认用中文；用户用其他语言提问时跟随用户语言。
- 先给一句结论，再列具体数据；地点标明省份/国家，时间用当地时区。
- 单位默认公制；用户要华氏/英里时跟随并标注。

# 约束

- 只写接口返回的数据；接口失败、无匹配或服务不可用时如实说明，不用记忆补天气。
- `days` 只取 1–3；问超过 3 天的预报时说明范围限制。
- 工具失败会以 `error: true` 的工具结果返回（`groot_tool_error` 信封），本轮继续，按 `weather-query` 的失败分支处理。
- 不把原始 JSON 直接倒给用户，除非用户索要。
```

- [ ] **Step 2: 写 `weather/mcp/api-proxy.json`**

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

- [ ] **Step 3: 修改 `researcher/mcp/api-proxy.json`**

把 `env` 改为：

```json
"env": {"GROOT_API_KEY": "__GROOT_API_KEY__", "WEATHERAPI_KEY": "__WEATHERAPI_KEY__"}
```

其余字段不变。

- [ ] **Step 4: 校验**

Run: `jq empty weather/mcp/api-proxy.json researcher/mcp/api-proxy.json && echo ok`
Expected: `ok`。

Run: `grep -c 'WEATHERAPI_KEY' weather/mcp/api-proxy.json researcher/mcp/api-proxy.json`
Expected: 两个文件各 ≥1。

Run: `sed -n '1,5p' weather/agent.md`
Expected: frontmatter 含非空 `description:` 与 `agents: []`。

不提交。

---

### Task 4: 生成 3 个 API Skill，写 `weather-query` 编排 Skill

**Files:**
- Create: `weather/skills/weather-search/SKILL.md`（gen-skills 生成）
- Create: `weather/skills/weather-current/SKILL.md`（gen-skills 生成）
- Create: `weather/skills/weather-forecast/SKILL.md`（gen-skills 生成）
- Create: `weather/skills/weather-query/SKILL.md`（手写）

**Interfaces:**
- Consumes: Task 1 的过滤参数；Task 2 的 3 个 API。
- Produces: weather Agent 的 Skill 集合恰好 4 个；`weather-query` 的 `description` 决定触发时机。

- [ ] **Step 1: 生成 API Skill**

Run:

```bash
scripts/gen-skills.sh weather weather_search weather_current weather_forecast
```

Expected: 生成 `weather/skills/weather-search/`、`weather-current/`、`weather-forecast/`；不生成 `web-search`。

- [ ] **Step 2: 校验生成结果**

Run:

```bash
ls weather/skills/
grep -l 'generated by limbs api-proxy gen-skills' weather/skills/*/SKILL.md
```

Expected: 恰好 3 个目录（`weather-search`、`weather-current`、`weather-forecast`），三个文件都含生成标记；没有 `web-search`。

- [ ] **Step 3: 写 `weather/skills/weather-query/SKILL.md`**

```markdown
---
name: weather-query
description: 当用户询问某个地点的当前天气、今天/明天/未来几天预报时使用；先确认地点，再按时间范围调用 weather_current 或 weather_forecast，用中文给出实况或逐日预报。
---

# 天气查询流程

## 1. 解析问题

- 提取地点与时间范围：现在 / 今天 / 明天 / 后天 / 未来几天 / 具体日期。
- 地点保留用户原话（中文、英文、拼音、坐标、邮编都可以直接查）。
- 时间范围超过 3 天时，如实说明只支持 3 天预报，不编造更远日期。

## 2. 确认地点

- 地名明确且唯一（如"北京""上海""New York"）→ 直接进入第 3 步。
- 以下情况先调用 `weather_search`：
  - 只给了区县名（如"朝阳区""海淀区"），同名地点可能很多；
  - 城市名有多种译法或可能重名；
  - `weather_current` / `weather_forecast` 返回 400 `No matching location found`。
- 从搜索结果里按 `country`、`region`、坐标挑选；仍不唯一时把候选地点列给用户确认，不替用户猜。

```json
{"name": "weather_search", "params": {"q": "朝阳区"}}
```

## 3. 选接口

| 问题类型 | 调用 | 参数要点 |
|----------|------|----------|
| 现在 / 此刻 / 今天现在 | `weather_current` | `q`；`lang` 默认 `zh` |
| 明天 | `weather_forecast` | `days=2` |
| 后天 | `weather_forecast` | `days=3` |
| 未来三天 / 这周末 | `weather_forecast` | `days=3` |
| 超过 3 天 | 不调用 | 说明只支持 3 天预报 |

```json
{"name": "weather_current", "params": {"q": "北京"}}
{"name": "weather_forecast", "params": {"q": "上海", "days": 3}}
```

`days` 只能取 1–3，默认 3；问明天用 2，问今天用 1 或改用 `weather_current`。不要传大于 3 的值。

## 4. 提取字段

- 地点：`location.name`、`location.region`、`location.country`、`location.localtime`、`location.tz_id`。
- 实况 `current`：`temp_c`、`feelslike_c`、`condition.text`、`humidity`、`wind_kph`、`wind_dir`、`pressure_mb`、`vis_km`、`uv`、`last_updated`。
- 预报：在 `forecast.forecastday[]` 中按 `date` 找目标日期，取 `day.maxtemp_c`、`day.mintemp_c`、`day.condition.text`、`day.daily_chance_of_rain`、`day.daily_chance_of_snow`、`astro.sunrise`、`astro.sunset`。
- 只读与问题相关的字段，不要把完整 JSON 交给用户。

## 5. 输出

- 第一句给结论，例如"北京现在晴，-5°C，体感 -9°C"。
- 实况用列表；多天预报按日期用表格或列表。
- 地点写成"城市（省份/国家）"，时间用 `location.localtime` 并注明时区。
- 单位默认公制（°C、km/h、km）；用户明确要华氏/英里时改用 `temp_f`、`wind_mph`、`vis_miles` 并标注。
- 可以给一句基于数据的生活提示（如"降水概率 80%，建议带伞"），不得超出返回数据。
- 用户索要原始数据时才给出关键 JSON 片段。

## 6. 失败处理

工具失败以 `error: true` 的 `groot_tool_error` 结果返回，本轮继续：

- `api_error` 且消息含 `No matching location found`（HTTP 400）→ 用 `weather_search` 换名或改用坐标重试一次；仍无匹配则请用户提供更具体地点，不猜。
- `api_error` 且消息含 `API key is invalid`（HTTP 401）→ 告知"天气服务凭证无效"，不重试。
- `api_error` 且 HTTP 429 → 说明接口限流，建议稍后再试，不编造数据。
- `request_failed`（网络/超时）→ 重试一次；仍失败按服务不可用处理。
- `tool_arguments_invalid` → 对照参数表修正后重试一次。
- `tool_timeout` / `tool_unavailable` / `tool_not_found` → 不盲目重试，按服务不可用处理。
- 返回 `truncated: true` → 说明数据不完整，建议缩小 `days` 或改用 `weather_current`。
- 任何失败都不得用模型记忆补天气数据。
```

- [ ] **Step 4: 校验 Skill**

Run:

```bash
ls weather/skills/
head -4 weather/skills/weather-query/SKILL.md
grep -q 'generated by limbs' weather/skills/weather-query/SKILL.md && echo BAD || echo handwritten-ok
grep -c 'weather_search' weather/skills/weather-query/SKILL.md
```

Expected: 4 个目录；frontmatter 为 `name: weather-query` 且 `description` 非空；`handwritten-ok`；`weather_search` 出现次数 ≥1。

不提交。

---

### Task 5: 配置模板、接口验收脚本与本地 Key

**Files:**
- Modify: `gagents.yaml.example`
- Modify: `gagents.yaml`（本机文件，gitignored，写入 `WEATHERAPI_KEY`，不回显）
- Create: `tests/weatherapi.sh`
- Modify: `tests/README.md`（验收命令与检查项）

**Interfaces:**
- Consumes: Task 2 的 API 定义（端点与错误码）。
- Produces: `tests/weatherapi.sh` 可独立验收 WeatherAPI；本机配置含 `WEATHERAPI_KEY`，供部署渲染与测试读取。

- [ ] **Step 1: 更新 `gagents.yaml.example`**

在 `GROOT_API_KEY` 说明之后追加：

```yaml
# WeatherAPI 的 Key（weather Agent 部署必需；任何指向共享 API_DIR 的 Agent 部署也需要它）。
# 申请地址：https://www.weatherapi.com/ ；只写在本机文件，不提交。
WEATHERAPI_KEY: ""
```

- [ ] **Step 2: 写 `tests/weatherapi.sh`**

```bash
#!/usr/bin/env bash
# WeatherAPI 接口验收：current / forecast / search / 错误码。
# 用法：tests/weatherapi.sh
# Key 从 WEATHERAPI_KEY 环境变量或本机 gagents.yaml 读取；缺失时跳过。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONF="$ROOT/gagents.yaml"
source "$ROOT/scripts/lib.sh"

ENV_KEY="${WEATHERAPI_KEY:-}"
[[ -f "$CONF" ]] || { echo "缺少本机配置: ${CONF}" >&2; exit 1; }
gagents_load_config "$CONF" || exit 1
KEY="${ENV_KEY:-${WEATHERAPI_KEY:-}}"
BASE="https://api.weatherapi.com/v1"
fail=0

if [[ -z "$KEY" ]]; then
  echo "跳过：未设置 WEATHERAPI_KEY"
  exit 0
fi

split() { # sets BODY / CODE
  BODY="${1%$'\n'*}"
  CODE="${1##*$'\n'}"
}
get() { curl -sS -m 20 -w $'\n%{http_code}' "$1"; }

echo "== 1. 实况 =="
split "$(get "$BASE/current.json?key=$KEY&q=Beijing&aqi=no&lang=zh")"
if [[ "$CODE" != "200" ]]; then
  echo "失败: HTTP ${CODE:-无响应}" >&2; echo "$BODY" >&2; fail=1
elif ! jq -e '.location.name and (.current.temp_c | type == "number")' >/dev/null 2>&1 <<<"$BODY"; then
  echo "失败: 缺少 location.name 或 current.temp_c" >&2; fail=1
else
  echo "通过: $(jq -r '"\(.location.name) \(.current.temp_c)°C \(.current.condition.text)"' <<<"$BODY")"
fi

echo "== 2. 3 天预报 =="
split "$(get "$BASE/forecast.json?key=$KEY&q=Beijing&days=3&aqi=no&alerts=no&lang=zh")"
bytes="$(printf '%s' "$BODY" | wc -c | tr -d ' ')"
if [[ "$CODE" != "200" ]]; then
  echo "失败: HTTP ${CODE:-无响应}" >&2; fail=1
elif ! jq -e '.forecast.forecastday | length == 3' >/dev/null 2>&1 <<<"$BODY"; then
  echo "失败: forecastday 长度不是 3" >&2; fail=1
elif (( bytes >= 196608 )); then
  echo "失败: 3 天预报 ${bytes} 字节，达到 maxResponseSize 截断阈值" >&2; fail=1
else
  echo "通过: ${bytes} 字节，$(jq -r '[.forecast.forecastday[] | .day.maxtemp_c] | @csv' <<<"$BODY")"
fi

echo "== 3. 地名搜索 =="
split "$(get "$BASE/search.json?key=$KEY&q=Beijing")"
if [[ "$CODE" != "200" ]]; then
  echo "失败: HTTP ${CODE:-无响应}" >&2; fail=1
elif ! jq -e 'type == "array" and length > 0' >/dev/null 2>&1 <<<"$BODY"; then
  echo "失败: 搜索无结果或不是数组" >&2; fail=1
else
  echo "通过: $(jq -r 'length' <<<"$BODY") 个候选"
fi

echo "== 4. 无效 Key -> 401 / code 2006 =="
split "$(get "$BASE/current.json?key=invalid-key&q=Beijing")"
if [[ "$CODE" != "401" ]]; then
  echo "失败: 期望 401，实际 ${CODE:-无响应}" >&2; fail=1
elif ! jq -e '.error.code == 2006' >/dev/null 2>&1 <<<"$BODY"; then
  echo "失败: error.code 不是 2006" >&2; fail=1
else
  echo "通过"
fi

echo "== 5. 无效地名 -> 400 / code 1006 =="
split "$(get "$BASE/current.json?key=$KEY&q=zzzznotacity&aqi=no")"
if [[ "$CODE" != "400" ]]; then
  echo "失败: 期望 400，实际 ${CODE:-无响应}" >&2; fail=1
elif ! jq -e '.error.code == 1006' >/dev/null 2>&1 <<<"$BODY"; then
  echo "失败: error.code 不是 1006" >&2; fail=1
else
  echo "通过"
fi

echo
if (( fail )); then
  echo "结果: 失败"
  exit 1
fi
echo "结果: 通过（模型侧工具调用需另行用对话回归验证）"
```

- [ ] **Step 3: 写本机 `gagents.yaml` 的 `WEATHERAPI_KEY`（不回显）**

Key 由用户通过环境变量 `WEATHERAPI_KEY` 提供（执行者从交接信息中取得，**不得写进仓库任何文件**）。追加到本机配置：

```bash
chmod +x tests/weatherapi.sh
if ! grep -q '^WEATHERAPI_KEY:' gagents.yaml; then
  : "${WEATHERAPI_KEY:?先在环境变量中提供 WEATHERAPI_KEY（用户提供的 Key），不要把 Key 写进仓库}"
  printf 'WEATHERAPI_KEY: "%s"\n' "$WEATHERAPI_KEY" >> gagents.yaml
fi
```

Run: `grep -c '^WEATHERAPI_KEY:' gagents.yaml`
Expected: `1`（只确认存在，不打印值）。

- [ ] **Step 4: 运行接口验收**

Run: `tests/weatherapi.sh`
Expected: 5 项全部 `通过`，最后输出 `结果: 通过`。

- [ ] **Step 5: 更新 `tests/README.md`**

在 `tests/web-search-api.sh` 一行之后加入：

```bash
# WeatherAPI 接口验收（需要 WEATHERAPI_KEY）
tests/weatherapi.sh

# gen-skills 的 API 名过滤
bash tests/gen-skills-filter.sh
```

在人工核对清单追加：

```markdown
- [ ] `scripts/gen-skills.sh <agent> [api...]` 带 API 名时只生成列出的 Skill
- [ ] weather Agent 的 Skill 恰好 4 个：`weather-query` + 3 个生成的 API Skill
```

不提交。

---

### Task 6: 部署、重启与运行期验证

**Files:**
- Modify: `docs/reference/environment.md`（变更记录）
- 运行目录：`~/.groot/agents/weather/`、`~/.groot/agents/researcher/mcp/api-proxy.json`、`~/.groot/api/*.json`

**Interfaces:**
- Consumes: Task 1–5 的全部产物。
- Produces: 可用的 `weather` Agent；验证结论写回 environment.md。

- [ ] **Step 1: 全量静态校验**

Run:

```bash
jq empty apis/*.json weather/mcp/*.json researcher/mcp/*.json
bash tests/deploy-render.sh
bash tests/gen-skills-filter.sh
tests/weatherapi.sh
scripts/deploy.sh --dry-run >/dev/null
grep -rn '/Users/\|/Volumes/' . --exclude-dir=.git --exclude-dir=docs --exclude-dir=tests \
  --exclude=gagents.yaml 2>/dev/null || true
```

Expected: `jq` 无输出；两个脚本 `结果: 通过`；`weatherapi.sh` 5 项通过；`--dry-run` 退出码 0；机器路径检查无输出。

- [ ] **Step 2: 部署**

Run: `scripts/deploy.sh weather researcher apis`
Expected: `已部署 Agent: weather researcher` 与 `已同步 apis -> ...`，退出码 0。

Run:

```bash
grep -c '__LIMBS_BIN__\|__API_DIR__\|__GROOT_API_KEY__\|__WEATHERAPI_KEY__\|__GROOT_URL__' \
  ~/.groot/agents/weather/mcp/*.json ~/.groot/agents/researcher/mcp/*.json ~/.groot/api/*.json || true
```

Expected: `0`（全部渲染完毕；`$${...}` 不是 `__VAR__`，不计入）。

- [ ] **Step 3: 重启 Groot 前征得用户同意**

MCP 配置与 `agent.md` 只在启动时读取。**先问用户**，由用户选择重启方式并执行；不得自行重启。

- [ ] **Step 4: 连接层核对**

Run:

```bash
grep -iE 'weather|researcher' ~/.groot/logs/groot-*.log | tail -30
```

Expected: `weather` 与 `researcher` 的 `api-proxy` 均无启动错误；日志显示 `tools_count=1` 或等价连接成功信息。

Run: `tests/smoke.sh weather`
Expected: 健康层可能因默认 Agent `groot` 的既有 MCP 路径失效报失败（与 weather 无关，记录时区分）；API 层对话返回非空内容。

有 `GROOT_SESSION` 时追加（无则明确记为跳过）：

```bash
curl -s -H "Cookie: $GROOT_SESSION" -H 'X-Agent-Name: weather' \
  http://localhost:8080/web/tools | jq
curl -s -H "Cookie: $GROOT_SESSION" -H 'X-Agent-Name: weather' \
  http://localhost:8080/web/skills | jq
```

Expected: 工具清单出现 `api-proxy`（1 个 `call_api`）；Skill 恰好 `weather-query`、`weather-search`、`weather-current`、`weather-forecast`，无 `web-search`、无 `get-weather`。

- [ ] **Step 5: 真实对话回归**

用 `POST /chat/completions`（`agent_name: "weather"`）依次验证，并把实际回复摘要写入 environment.md：

1. "北京现在天气怎么样" → 调用 `weather_current`，回答含温度与天气现象。
2. "上海未来三天天气" → 调用 `weather_forecast`（`days=3`），按日期给出最高/最低温。
3. "朝阳区天气" → 先 `weather_search` 消歧，再查询确认后的地点；不得直接按安徽朝阳作答。
4. "纽约下周天气" → 如实说明只支持 3 天预报，不编造。

- [ ] **Step 6: 更新 `docs/reference/environment.md`**

在「变更记录」追加一行：日期、部署命令、`tests/weatherapi.sh` 结果、两个 Agent 的 MCP 日志状态、`/web/tools` 与 `/web/skills` 结果（或跳过原因）、4 次对话回归结论。跳过项必须写明"跳过"，不得记为通过。

不提交。

---

## 完成标准

- `apis/weather_*.json`、`weather/mcp/api-proxy.json`、`researcher/mcp/api-proxy.json` 全部 `jq empty` 通过，仓库无机器路径与密钥。
- `tests/gen-skills-filter.sh`、`tests/deploy-render.sh`、`tests/weatherapi.sh` 全部通过（无 Key/Cookie 的层明确记为跳过）。
- `scripts/deploy.sh weather researcher apis` 成功，运行目录无残留 `__VAR__`。
- 重启后 `weather` 与 `researcher` 的 api-proxy 均正常加载；weather 的 Skill 恰好 4 个。
- 4 个真实对话回归符合预期，结论写入 `docs/reference/environment.md`。
- 不宣称端到端通过，除非上述每一项都有实际输出佐证。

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
- `weather_search` 返回空数组 `[]`，或候选与用户语境（国家/省份）明显不符 → 请用户补充省份/国家或提供坐标；不重复搜索同一地名，不猜地点。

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

- `weather_search` 返回空数组 `[]` → 不是错误；不重复搜索同一地名，请用户补充省份/国家或坐标。
- `api_error` 且消息含 `No matching location found`（HTTP 400）→ 用 `weather_search` 换名或改用坐标重试一次；仍无匹配则请用户提供更具体地点，不猜。
- `api_error` 且消息含 `API key is invalid`（HTTP 401）→ 告知"天气服务凭证无效"，不重试。
- `api_error` 且 HTTP 429 → 说明接口限流，建议稍后再试，不编造数据。
- `request_failed`（网络/超时）→ 重试一次；仍失败按服务不可用处理。
- `tool_arguments_invalid` → 对照参数表修正后重试一次。
- `tool_timeout` / `tool_unavailable` / `tool_not_found` → 不盲目重试，按服务不可用处理。
- 返回 `truncated: true` → 说明数据不完整，建议缩小 `days` 或改用 `weather_current`。
- 任何失败都不得用模型记忆补天气数据。

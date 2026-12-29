---
name: weather-forecast
description: "查询指定地点未来 1-3 天的预报：每日最高/最低温、天气、降水概率、日出日落与逐小时数据，返回 location、current、forecast。响应较大（3 天约 57KB），只取与问题相关的日期。days 只能取 1-3；q 无效返回 400，Key 无效返回 401。"
---

使用 api-proxy 的 **call_api** 工具调用 `weather_forecast`。

**调用示例：**

```json
{"name": "weather_forecast", "params": {"q": "<地点：城市名（中英文）、坐标（纬度,经度）或邮编>"}}
```

**参数：**

| 参数 | 类型 | 必填 | 默认值 | 说明 |
|------|------|------|--------|------|
| q | string | 是 | - | 地点：城市名（中英文）、坐标（纬度,经度）或邮编 |
| days | integer | 否 | 3 | 预报天数，只取 1-3，默认 3；按问题需要取最小天数（问明天用 2，问今天用 1 或改用 weather_current） |
| lang | string | 否 | zh | 天气描述语言代码，默认 zh（简体中文），英文用 en |

**返回：** `content` 是接口响应体的原始文本，`statusCode` 是 HTTP 状态码。带有 `"truncated": true` 时响应体被截断，内容不完整。

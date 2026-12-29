---
name: weather-search
description: "用 WeatherAPI 搜索城市，返回候选地点（name、region、country、lat、lon、url）。地名可能有歧义（区县名、同名城市、外文译名）时先调用，用国家/省份与坐标确认目标地点。q 必填且非空；无匹配时返回 HTTP 200 与空数组 []（不是错误）；q 为空返回 400。"
---

使用 api-proxy 的 **call_api** 工具调用 `weather_search`。

**调用示例：**

```json
{"name": "weather_search", "params": {"q": "<城市名、区县名或坐标（纬度,经度），支持中文、英文与拼音，如 北京、Shanghai、39.9,116.4>"}}
```

**参数：**

| 参数 | 类型 | 必填 | 默认值 | 说明 |
|------|------|------|--------|------|
| q | string | 是 | - | 城市名、区县名或坐标（纬度,经度），支持中文、英文与拼音，如 北京、Shanghai、39.9,116.4 |

**返回：** `content` 是接口响应体的原始文本，`statusCode` 是 HTTP 状态码。带有 `"truncated": true` 时响应体被截断，内容不完整。

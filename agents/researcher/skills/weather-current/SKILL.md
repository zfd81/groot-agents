---
name: weather-current
description: "查询指定地点的当前实况：温度、体感、天气现象、湿度、风、气压、能见度、UV，返回 location 与 current。适合回答“现在/今天此刻”的天气。q 无效返回 400，Key 无效返回 401。"
---

使用 api-proxy 的 **call_api** 工具调用 `weather_current`。

**调用示例：**

```json
{"name": "weather_current", "params": {"q": "<地点：城市名（中英文）、坐标（纬度,经度）或邮编>"}}
```

**参数：**

| 参数 | 类型 | 必填 | 默认值 | 说明 |
|------|------|------|--------|------|
| q | string | 是 | - | 地点：城市名（中英文）、坐标（纬度,经度）或邮编 |
| lang | string | 否 | zh | 天气描述语言代码，默认 zh（简体中文），英文用 en |

**返回：** `content` 是接口响应体的原始文本，`statusCode` 是 HTTP 状态码。带有 `"truncated": true` 时响应体被截断，内容不完整。

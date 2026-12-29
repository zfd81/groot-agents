---
name: web-search
description: "用 Groot 的 web-search 插件搜索公开网页，返回 title/url/snippet/resolved 结果列表，返回条数固定为 20。query 必须非空。resolved=false 的链接是 Google 跳转壳，不能直接抓取。参数非法返回 400，插件或上游不可用返回 503，错误信息在 content 中。"
---

使用 api-proxy 的 **call_api** 工具调用 `web_search`。

**调用示例：**

```json
{"name": "web_search", "params": {"query": "<非空搜索关键词，保留专有名词原文，支持 Google 搜索语法如 site:example.com>"}}
```

**参数：**

| 参数 | 类型 | 必填 | 默认值 | 说明 |
|------|------|------|--------|------|
| query | string | 是 | - | 非空搜索关键词，保留专有名词原文，支持 Google 搜索语法如 site:example.com |
| gl | string | 否 | us | 搜索地区代码，如 us、cn；默认 us |
| hl | string | 否 | en | 结果语言代码，如 en、zh-CN；默认 en |

**返回：** `content` 是接口响应体的原始文本，`statusCode` 是 HTTP 状态码。带有 `"truncated": true` 时响应体被截断，内容不完整。

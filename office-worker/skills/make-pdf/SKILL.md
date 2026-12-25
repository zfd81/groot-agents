---
name: make-pdf
description: 当用户要求生成 PDF（正式报告、可打印文档、对外发送的版本）时使用；选择仓库内置模板，填充数据后调用 render_document。
---

# PDF 生成流程

## 1. 准备内容

- 内容不足时先问：标题、范围、受众、必须包含的章节或数据。
- 先列提纲：标题、副标题、导语、章节（标题 + 段落 + 要点 + 表格）。
- 只使用用户或上游给出的内容；缺数据就省略，不编造。

## 2. 确定模板路径

本 Skill 的模板在 `<BaseDirectory>/templates/report.html`。

- Groot 加载 Skill 时会给出绝对路径的 `BaseDirectory`，把它和 `templates/report.html` 拼起来。
- **路径必须真实存在**：传入不存在的路径时，`render_document` 会把它当成内联 HTML，渲染出一页"路径文字"，不会报错。
- 不要自己写 HTML 模板，也不要引用网络资源。

## 3. 构造 data_json

`render_document` 的 `data_json` 是**一个 JSON 字符串**，结构：

```json
{
  "title": "标题",
  "subtitle": "副标题或日期",
  "kicker": "分类标签",
  "summary": "一段导语",
  "sections": [
    {
      "heading": "章节标题",
      "paragraphs": ["段落"],
      "bullets": ["要点"],
      "table": {"headers": ["列"], "rows": [["值"]]}
    }
  ]
}
```

- 只有 `title` 建议必填；其余字段可以省略，模板有默认值。
- `sections` 里每个对象的字段也都可以省略；`table` 需要同时给 `headers` 和 `rows`。
- 长文档拆成多个 `sections`，不要把全文塞进一个 `paragraphs`。
- 文本里可以出现中文标点与 `<`、`&` 等字符，模板会做 HTML 转义。

## 4. 调用工具

```json
{
  "name": "render_document",
  "arguments": {
    "template_html": "<BaseDirectory>/templates/report.html",
    "out_path": "20261214-营销分析报告-a1b2c3d4.pdf",
    "data_json": "{\"title\":\"营销分析报告\",\"subtitle\":\"2026-12-14\",\"summary\":\"本报告覆盖三个渠道。\",\"sections\":[{\"heading\":\"结论\",\"paragraphs\":[\"整体表现稳中有升。\"],\"bullets\":[\"收入增长 12%\",\"成本下降 3%\"],\"table\":{\"headers\":[\"指标\",\"本期\"],\"rows\":[[\"收入\",\"120\"]]}}]}",
    "theme": "corporate-blue",
    "design_mode": "standard"
  }
}
```

- `out_path` 只传文件名，不拼目录、不传绝对路径。
- `theme` 固定 `corporate-blue`。
- `design_mode` 默认 `standard`；正式对外文档可以用 `premium`。

## 5. 校验结果

- 只有 `status` 为 `ok` 且 `bytes` 大于 0 才算成功。
- `status` 为 `error` 时按 `agent.md` 的失败处理：
  - 含 `weasyprint`：PDF 引擎不可用，告知可先出 Word 版本，并请管理员按 README 安装。
  - 含 `data_json inválido`：修正 JSON 后最多重试一次。

## 6. 回复

按 `agent.md` 的回复格式：文件名本身就是链接文本，地址由 `__DOC_LINK_TEMPLATE__` 中的 `{file}` 替换成文件名得到。

不输出 JSON、绝对路径或工具原始返回。

---
name: make-word
description: 当用户要求把内容整理成 Word 文档（.docx，如报告、纪要、说明、合同草案）时使用；按块结构调用 create_word 生成文件，并按 agent.md 的约定返回文件名与链接。
---

# Word 生成流程

## 1. 准备内容

- 内容不足时先问：主题、范围、受众、必须包含的章节或数据。
- 先列提纲：标题、副标题、章节标题、要点、表格字段。不要跳过提纲直接堆段落。
- 只使用用户或上游给出的内容；缺数据就空着或说明，不编造。

## 2. 生成文件名

按 `agent.md` 的命名规则得到文件名，例如 `20261214-营销分析报告-a1b2c3d4.docx`。

- `out_path` 只传这个文件名，不拼目录、不传绝对路径。
- 扩展名必须是 `docx`。

## 3. 构造 blocks_json

`create_word` 的 `blocks_json` 是**一个 JSON 字符串**，不是数组对象。块类型：

| type | 字段 | 用途 |
|---|---|---|
| `kicker` | `text` | 封面小标签 |
| `h1` / `h2` / `h3` / `subheading` | `text` | 标题层级 |
| `p` | `text`，可选 `bold`、`italic` | 正文段落 |
| `bullet_list` | `items`（字符串数组） | 要点列表 |
| `table` | `headers`（数组）、`rows`（二维数组） | 数据表格 |
| `callout` / `card` | `text`，可选 `title` | 强调块 |

规则：

- 所有 `text` 必须是字符串；数字、布尔值会让生成失败。
- `table` 每行的长度必须等于 `headers` 的列数；多余的单元格会被丢弃，缺少的补空。
- 表格必须有 `headers`，不要只给 `rows`。
- 正文用 `p` 和 `bullet_list` 表达，不要把 Markdown 语法（`**加粗**`、`- 列表`）写进 `text`。
- `title` 非空时自动生成封面；日期或副标题放 `subtitle`。

示例（`blocks_json` 的实际值是下面这段转义后的字符串）：

```json
[
  {"type": "h2", "text": "结论"},
  {"type": "p", "text": "整体表现稳中有升。"},
  {"type": "bullet_list", "items": ["收入同比增长 12%", "成本下降 3%"]},
  {"type": "table", "headers": ["指标", "本期", "上期"], "rows": [["收入", "120", "107"], ["成本", "80", "82"]]},
  {"type": "callout", "title": "提示", "text": "下季度重点关注渠道费用。"}
]
```

## 4. 调用工具

```json
{
  "name": "create_word",
  "arguments": {
    "out_path": "20261214-营销分析报告-a1b2c3d4.docx",
    "title": "营销分析报告",
    "subtitle": "2026-12-14",
    "blocks_json": "[{\"type\":\"h2\",\"text\":\"结论\"},{\"type\":\"p\",\"text\":\"整体表现稳中有升。\"},{\"type\":\"bullet_list\",\"items\":[\"收入同比增长 12%\",\"成本下降 3%\"]},{\"type\":\"table\",\"headers\":[\"指标\",\"本期\",\"上期\"],\"rows\":[[\"收入\",\"120\",\"107\"],[\"成本\",\"80\",\"82\"]]}]",
    "theme": "corporate-blue"
  }
}
```

- `theme` 固定 `corporate-blue`。
- 不要传 `template_docx`、`context`，本 Agent 不使用模板填充。

## 5. 校验结果

- 只有 `status` 为 `ok` 且 `bytes` 大于 0 才算成功。
- `status` 为 `error` 时按 `agent.md` 的失败处理：JSON 结构错误最多重试一次，其他原因如实说明。

## 6. 回复

按 `agent.md` 的回复格式：文件名本身就是链接文本，地址由 `__DOC_LINK_TEMPLATE__` 中的 `{file}` 替换成文件名得到。

不输出 JSON、绝对路径或工具原始返回。

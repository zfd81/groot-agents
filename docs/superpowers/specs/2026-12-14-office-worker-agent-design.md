# `office-worker` Agent 设计

> **范围**：本仓库新增 Agent `office-worker`（目录 `office-worker/`），把 AI 已经写好的内容落成 Word / Excel / PDF 文件，返回文件名与可点击的下载链接。
> **前置**：下载出口由外部维护的 Groot 插件 `file-download` 提供，契约以部署方的《file-download 插件设计》（2026-12-14）为准；Agent 只依赖 1.7.3 列出的事实。

## 一、功能设计

### 1.1 定位

`office-worker` 是**排版与落盘专家**：内容由用户或上游 Agent 提供，它负责把内容组织成 MCP 能接受的结构，生成文件、写进扁平的输出目录，并在回复中给出文件名和第三方平台的下载链接。

它做的是"内容 → 文件"的转换，不做内容分析、不做联网检索、不判断事实真伪。

适合交给它的问题：

- "把上面这段分析整理成 Word。"
- "把这份结论做成 PDF 正式报告。"
- "把这组数据做成一个 Excel，第一张表明细，第二张表汇总。"
- "同时给我 Word 和 PDF 两个版本。"

不属于它的工作：

- 联网调研、事实核查、来源追溯（由 `researcher` 或调用方完成）。
- 读取、解析用户上传的 Word / Excel / PDF 原件。
- 图片处理、PPT、邮件合并、PDF 签名与脱敏。

### 1.2 边界

| 做 | 不做 |
|---|---|
| 把给定内容组织成块 / 表 / 模板数据 | 编造数据、结论或来源 |
| 生成 `.docx`、`.xlsx`、`.pdf` | 生成 `.pptx`、图片、CSV、HTML |
| 按固定规则命名、写入扁平输出目录 | 删除、移动、列出输出目录 |
| 返回文件名与下载链接 | 提供绝对磁盘路径、文件字节流 |
| 内容不足时向用户澄清 | 自行假设缺失数据 |
| 报告工具失败原因 | 重试超过一次或伪造成功 |

### 1.3 调用链

```
第三方平台 ── POST /chat/completions（agent_name=office-worker）
                 │
                 ▼
            office-worker（LLM + Skill）
                 │  create_word / create_excel / render_document
                 ▼
       office-worker-mcp ──▶ <DOC_OUTPUT_DIR>/<文件名>
                 │
                 ▼
            回复：文件名 + 下载链接
                 │
终端用户点击 ──▶ 第三方下载地址 ──▶ /plugins/file-download?file=<文件名> ──▶ 文件
```

### 1.4 资产清单

| 类型 | 名称 | 说明 |
|---|---|---|
| Agent 定义 | `office-worker/agent.md` | 角色、工具、固定约定、回复格式、失败处理 |
| Skill | `skills/make-word` | Word 块结构与调用步骤 |
| Skill | `skills/make-excel` | Excel sheet 结构与调用步骤 |
| Skill | `skills/make-pdf` | PDF 模板选择、数据填充与渲染步骤 |
| 模板 | `skills/make-pdf/templates/report.html` | 中文报告模板，含 CJK 字体、中文页脚、转义 |
| MCP | `mcp/office-worker.json` | office-worker-mcp 的 stdio 配置 |
| 文档 | `office-worker/README.md` | 使用手册，部署时排除 |

不新增 `apis/*.json`，不新增 Python 插件代码。

### 1.5 Agent 定义

```yaml
---
description: 文档生成助手：把给定内容排版成 Word、Excel 或 PDF，返回可点击下载的文件链接
agents: []
---
```

- `agents: []`：不委派。内容由调用方或 `researcher` 提供，本 Agent 只做生产。
- 不指定 `model`：沿用平台默认对话模型；要求该模型能稳定输出 JSON 字符串参数（`blocks_json`、`sheets_json`、`data_json`）。
- 正文保持简短：角色、工具、固定约定、回复格式、失败处理；格式细节放进 Skill。

### 1.6 工具集

**MCP 配置** `office-worker/mcp/office-worker.json`：

```json
{
  "name": "office-worker",
  "type": "stdio",
  "description": "本地文档生成 MCP（Word / Excel / PDF）",
  "isActive": true,
  "error_policy": "report",
  "timeout_seconds": 300,
  "command": "/bin/sh",
  "args": [
    "-c",
    "mkdir -p \"__DOC_OUTPUT_DIR__\" && cd \"__DOC_OUTPUT_DIR__\" && exec \"__OWI_BIN__\""
  ],
  "env": {
    "OFFICE_WORKER_ALLOWED_DIR": "__DOC_OUTPUT_DIR__"
  },
  "tools": [
    {"name": "create_word"},
    {"name": "create_excel"},
    {"name": "render_document"}
  ]
}
```

- `command` 固定 `/bin/sh`；`args` 里的 `__OWI_BIN__` 与 `__DOC_OUTPUT_DIR__` 由部署脚本渲染。`command` 不做 `~` 与环境变量展开，`args` 会做 `${VAR}` 展开（本配置不依赖它）。
- `OFFICE_WORKER_ALLOWED_DIR` 是写盘闸门：`safe_out()` 拒绝任何不在该目录内的 `out_path`。
- `error_policy` / `timeout_seconds` 在支持这两个字段的 Groot 版本上生效；旧版本用 `json.Unmarshal` 忽略未知字段，不影响加载。
- 只开 3 个工具：
  - `create_word`、`create_excel`、`render_document` 覆盖三种目标格式；
  - 不开放 `create_pptx`（首版不做 PPT）、`convert_to_pdf`（依赖未安装的 LibreOffice）、`edit_*` / `pdf_*` / `mail_merge` / `read_office`（超出边界，且每个工具都占模型上下文）；
  - 不开放 `list_themes`：主题固定用内置 `corporate-blue`，不需要模型查询；
  - 不开放 `environment_status`：PDF 失败时错误信息已包含缺失依赖，Agent 也无法安装。

**工具返回语义**（Skill 与提示词必须按此分支）：

```json
{"status": "ok", "path": "<绝对路径>", "bytes": 12345, "next_steps": ["..."]}
{"status": "error", "error": "<原因>"}
```

`status: "error"` 是**一次成功的工具调用**里返回的业务失败，模型必须检查 `status`，不能因为工具调用没报错就宣布成功。进程崩溃、超时等由 Groot 以 `error: true` 的工具结果返回（`groot_tool_error`），本轮继续，按失败分支处理。

### 1.7 固定约定

#### 1.7.1 输出目录

- 根目录：`DOC_OUTPUT_DIR`，部署时取 `~/.groot/output`；**文件平铺**，不建日期子目录。
- 目录由 MCP 配置掌握：`command` 用 `/bin/sh -c` 先 `mkdir -p`、再 `cd` 到该目录，最后 `exec` office-worker-mcp。MCP 进程的工作目录就是输出根目录，模型只传文件名（相对路径），不需要知道绝对路径。
- `OFFICE_WORKER_ALLOWED_DIR` 仍设成同一目录，作为 `safe_out()` 的写盘闸门；即使模型传了绝对路径，也只能落在该目录内。
- 文件名不得包含 `/` 或 `\`：`safe_out()` 会放行子目录，但 `file-download` 按平铺文件名查找，子目录里的文件会变成死链。
- 该目录必须与 `file-download` 插件在磁盘模式下的读取根目录完全一致。
- **v1 不做自动清理**：文件只增不减，删除由部署方按需手工执行；Agent 与插件都不具备删除能力。
- `file-download` 若配置成 MinIO 桶模式，本 Agent 无法直接配合：office-worker-mcp 只写本地磁盘，没有上传工具。此时需要部署方另有同步机制把文件写入桶，Agent 不负责上传。

#### 1.7.2 文件名

- 文件名：`<yyyyMMdd>-<主题>-<后缀>.<ext>`，全局唯一（目录是平铺的，重名会直接覆盖）。
  - `<yyyyMMdd>`：8 位日期，必须来自调用方或用户，不由模型猜测（见 1.7.4）。放在最前面，便于按日期排序、查找与清理。
  - `<主题>`：由标题提炼，去掉 `/`、`\`、`:`、`*`、`?`、`"`、`<`、`>`、`|`、`&`、`#`、`%`、`+`、`=` 和所有空白字符（空格、制表符、换行，替换为 `-`），最长 40 个字符，保留中文。
  - `<后缀>`：`system` 消息里带 `请求号：<id>` 时，取 `<id>` 前 8 位（只保留 `[a-z0-9]`）；否则生成 8 位小写十六进制随机串。同一轮内不得重复。
- 连字符只用于分隔字段；去掉分隔符就是 `yyyyMMdd + 主题 + 后缀`。
- 扩展名只能是 `docx` / `xlsx` / `pdf`。
- 文件名整体按 UTF-8 不超过 255 字节（插件上限；主题 40 个字符内正常远低于该值）。文件名以日期开头，因此不会以 `.` 开头，也不含控制字符。
- 文件参数 `file` 就是文件名本身，不带任何路径。

#### 1.7.3 下载链接

- 链接由 Agent 按模板生成，模板是 `agent.md` 中的占位符 `__DOC_LINK_TEMPLATE__`，部署时由 `scripts/deploy.sh` 按 `gagents.yaml` 的 `DOC_LINK_TEMPLATE` 渲染。**可配置的只有这一处**，Agent 不内置任何域名。
- 模板里 `{file}` 填入文件名原值（保持 UTF-8，不手工百分号编码；浏览器或网关按 URL 规则编码一次即可）。两种常见形态：
  - 查询串式：`https://docs.<客户域名>/download?file={file}`
  - 路径式：`https://docs.<客户域名>/dl/{file}`
- 具体用哪一种、域名是什么，由第三方平台的下载网关决定；Agent 只负责替换 `{file}`。
- 第三方平台若把请求透传到仓库外的 `file-download` 插件，该插件的查询参数名是 `filename`（不是 `file`），模板写成 `...?filename={file}`；插件磁盘模式的读取根目录（或 MinIO 桶）必须与 `DOC_OUTPUT_DIR` 一致，否则下载返回 404。
- 该地址由第三方平台提供并转发到 `/plugins/file-download?filename=...`；Agent 不关心转发实现。
- 插件侧事实（联调时核对）：
  - 路由 `GET /plugins/file-download`，Groot 只注册精确路径，不代理子路径；鉴权由 Groot 的 Bearer API Key 完成，插件不自行验签；
  - 存储为磁盘固定目录或 MinIO 固定桶，文件平铺，对象名等于文件名；Agent 只能配合磁盘模式；
  - 响应是文件字节流 + `Content-Disposition`（中文文件名不乱码）；
  - 错误为 400 文件名非法 / 404 不存在 / 503 存储不可用，这些错误不经过 Agent。
  - 插件启动时要求 `disk.root` 已存在；改插件配置后需重新发布并重启 Groot（插件不热加载，宿主副本会被下次发布覆盖）；
  - 下载响应不设 `Content-Length`、忽略 `Range`，客户端不能显示百分比进度或续传；
  - 插件日志记录文件名（不含内容），文件名带业务主题时按日志敏感级别管理。
  - 客户端预期：`200` 为文件字节流（`Content-Disposition` 中文不乱码）；`400` 文件名非法；`404` 文件不存在；`503` 存储不可用可重试。
  - 客户端必须对 `filename` 做 URL 编码：把未编码的中文直接放进请求行，HTTP 层会返回 `400 Invalid HTTP request received`（浏览器点击链接会自动编码，服务端程序需显式编码）。

#### 1.7.4 日期

- 文件名以 `yyyyMMdd` 开头，日期必须真实、与生成当天一致。
- 来源优先级：
  1. 调用方在 `system` 消息里给出：`今天是 YYYY-MM-DD`；
  2. 用户消息里明确写了日期；
  3. 都没有时向用户提一个短问题确认日期。
- 不使用模型记忆中的日期猜——模型不知道"今天"是哪天。
- 文档正文的日期同样只在明确给出时写入。

### 1.8 工作流程

1. **识别格式**：Word、Excel、PDF 中的哪一种或哪几种。
2. **确认日期**：取调用方或用户给出的当天日期；没有就问，不猜（见 1.7.4）。
3. **核对内容**：缺数据、缺范围、缺受众时先问清楚，一次问全。
4. **组织内容**：先列提纲（标题、章节、表格字段）；多种格式共用同一份提纲。
5. **加载 Skill**：按格式调用 `make-word` / `make-excel` / `make-pdf`；多种格式逐个处理。
6. **生成文件**：按 Skill 规定的参数结构调用工具，`out_path` 只传文件名（例如 `20261214-营销分析报告-a1b2c3d4.docx`），不拼目录。
7. **校验结果**：只接受 `status: "ok"` 且 `bytes` 大于 0；`status: "error"` 按 1.11 处理。
8. **回复**：给出标题、文件名、下载链接；多个文件逐条列出。

### 1.9 格式规格

#### 1.9.1 Word（`create_word`）

参数：`out_path`（只传文件名）、`title`、`subtitle`、`blocks_json`（**JSON 字符串**）、`theme`。

- `title` 非空时生成封面（kicker + 大标题 + 副标题）；`subtitle` 用来放日期或副标题——工具没有 `date` 参数。
- 块类型与字段：

| type | 字段 | 说明 |
|---|---|---|
| `kicker` | `text` | 封面小标签，字母会自动转大写（中文不受影响） |
| `h1` / `h2` / `h3` / `subheading` | `text` | 标题层级 |
| `p` | `text`，可选 `bold`、`italic` | 正文段落 |
| `bullet_list` | `items`（字符串数组） | 要点列表 |
| `table` | `headers`、`rows` | 数据表格 |
| `callout` / `card` | `text`，可选 `title` | 强调块 |

- `blocks_json` 必须传字符串，不是数组；数组会被参数校验拒绝。
- 所有 `text` 必须是字符串；数字、布尔值会让 python-docx 报错。
- 表格每行长度必须等于表头列数：多余的单元格被静默丢弃，缺少的补空。
- 表格至少要有 `headers`；只有行没有表头时按第一行推断列数，容易错位。
- 主题固定 `corporate-blue`。

#### 1.9.2 Excel（`create_excel`）

参数：`out_path`（只传文件名）、`title`、`sheets_json`（**JSON 字符串**）、`theme`、`auto_filter`。

每张表的字段：

| 字段 | 必填 | 说明 |
|---|---|---|
| `name` | 否 | 工作表名，≤31 字符；不能含 `[ ] : * ? / \` |
| `headers` | 是 | 表头字符串数组 |
| `rows` | 是 | 二维数组，每行长度与表头一致 |
| `auto_filter` | 否 | 单表覆盖默认值 |

- 首张表有 `title` 时自动生成封面（kicker、标题、分隔带），数据表头从第 6 行开始。
- 数字必须传数字类型（`1`、`1.5`）才会应用千分位格式；传字符串会当文本。
- 空单元格用 `null`；日期用 `YYYY-MM-DD` 文本。
- 首列放维度（时间、地区、分类），后续列放指标。
- 首版不生成图表：`charts` 的异常会被静默吞掉，无法从返回值判断是否成功；用户要图表时明确告知暂不支持。
- 主题固定 `corporate-blue`。

#### 1.9.3 PDF（`render_document`）

参数：`template_html`（模板文件绝对路径）、`out_path`（只传文件名）、`data_json`（**JSON 字符串**）、`theme`、`design_mode`。

- 模板：`<Skill BaseDirectory>/templates/report.html`。BaseDirectory 由 Groot 在加载 Skill 时给出，模型据此拼绝对路径。
- **路径必须存在**：传入不存在的路径时，MCP 会把它当内联 HTML 渲染，得到一页"路径文字"的 PDF，不会报错。
- 模板数据契约（顶层字段全部有默认值）：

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

- `design_mode` 默认 `standard`；正式对外文档可用 `premium`。

**模板硬约束**（实现时必须满足）：

- Jinja 环境是 `StrictUndefined`：模板里任何变量必须写默认值，例如 `{{ title|default("") }}`、`{% for s in sections|default([]) %}`；否则缺字段会让整次渲染失败。
- `autoescape=False`：所有用户文本必须显式转义 `{{ text|e }}`，表格单元格同样处理。
- 默认页脚是西班牙语 `Página X de Y`（`_BASE_CSS` 与 `PREMIUM_CSS` 都写死了）；模板自己的 `<style>` 要覆盖 `@page { @bottom-center { content: "第 " counter(page) " 页 / 共 " counter(pages) " 页"; } }`。
- 字体栈写 `"PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "Source Han Sans SC", sans-serif`。
- 模板 CSS 在注入的主题 CSS 之后加载，同优先级下后者生效，覆盖页脚依赖这一点。

### 1.10 回复格式

单个文件：

```markdown
已生成《营销分析报告》。

[20261214-营销分析报告-a1b2c3d4.docx](https://docs.example.com/download?file=20261214-营销分析报告-a1b2c3d4.docx)
```

- **文件名本身就是链接文本**，点文件名即下载；不另起"下载"行。
- 多个文件逐条列出，每条都是"文件名即链接"，不合并成一句。
- 链接地址来自 `DOC_LINK_TEMPLATE` 配置，Agent 不内置域名。
- 不输出 JSON、不输出绝对磁盘路径、不输出工具原始返回。
- 文件名以调用方给出的 8 位日期开头；链接文本与 URL 里的文件参数必须完全一致。
- 生成失败时不给文件名与链接，按 1.11 说明原因。

### 1.11 失败处理

| 现象 | 处理 |
|---|---|
| `status: "error"`，含 `blocks_json inválido` / `sheets_json inválido` / `data_json inválido` | 修正 JSON 结构后重试一次；仍失败则说明"文档结构生成失败"，请用户简化内容 |
| `status: "error"`，含 `fuera del directorio permitido` | 输出目录配置问题，告知"请联系管理员"，不重试 |
| `status: "error"`，含 `weasyprint` | PDF 引擎未安装，告知"PDF 生成当前不可用，可先提供 Word 版本"，并建议管理员按 README 安装 |
| `status: "error"`，其他原因 | 概括原因后重试一次；仍失败则说明失败 |
| `groot_tool_error` + `tool_timeout` | 说明生成超时，建议缩小篇幅或拆分文件；不自动重试大文档 |
| `groot_tool_error` + `tool_unavailable` / `tool_not_found` | 说明文档服务不可用，请稍后重试，不重试 |
| 内容不足 | 先问，不生成 |
| 用户要 `.pptx`、图片、CSV | 说明不支持，给出替代（Word / PDF / Excel） |

第三方转发下载时出现的 400 / 404 / 503 不经过 Agent：404 表示文件不存在（例如已被部署方手工删除），由第三方给出相应提示。

任何失败都不得编造文件名、链接或"已生成"。

### 1.12 部署与配置

#### 1.12.1 新增配置变量

写入 `gagents.yaml.example` 与本机 `gagents.yaml`：

| 变量 | 含义 | 示例 |
|---|---|---|
| `OWI_BIN` | `office-worker-mcp` 可执行文件绝对路径 | `~/.groot/venvs/office-worker/bin/office-worker-mcp` |
| `DOC_OUTPUT_DIR` | 文档输出根目录（与 `file-download` 磁盘模式一致） | `~/.groot/output` |
| `DOC_LINK_TEMPLATE` | 第三方下载地址模板，`{file}` 为占位符 | `https://docs.example.com/download?file={file}` |

#### 1.12.2 安装 office-worker-mcp

```bash
python3 -m venv ~/.groot/venvs/office-worker
~/.groot/venvs/office-worker/bin/pip install --upgrade pip
~/.groot/venvs/office-worker/bin/pip install "office-worker-mcp[pdf]"
~/.groot/venvs/office-worker/bin/pip show office-worker-mcp
```

- Python 3.9+；本机 Python 3.15 的全部依赖均有 wheel（已验证）。
- `[pdf]` 额外安装 WeasyPrint；本机 Homebrew 已具备 Pango / Cairo，无需再装系统库。
- 不安装 LibreOffice，因此 `convert_to_pdf` 不可用、也不在白名单里。
- 安装后用一段最小 HTML 调一次 `render_document` 验证 PDF 能力（见 1.13）。

#### 1.12.3 部署脚本扩展

`scripts/deploy.sh` 当前只渲染 `mcp/*.json` 与 `apis/*.json`。本 Agent 需要把下载地址模板渲染进 `agent.md`，因此脚本增加：

- 预检与渲染范围扩展到 `agent.md` 与 `skills/*/SKILL.md`；
- `mcp/*.json` 里的 `__OWI_BIN__` 与 `__DOC_OUTPUT_DIR__` 沿用现有渲染机制；
- `agent.md` 只需要渲染 `__DOC_LINK_TEMPLATE__`（下载地址模板），不再需要输出目录占位符；
- 规则不变：占位符缺失时中止部署；`README.md` 仍不参与渲染、不参与同步。

#### 1.12.4 部署与生效

1. `scripts/deploy.sh office-worker --dry-run`：确认输出里没有 `office-worker/README.md`。
2. `scripts/deploy.sh office-worker`。
3. 重启 Groot（`agent.md` 与 `mcp/` 不热加载）。
4. 核对 `/web/tools`（`X-Agent-Name: office-worker`）只有 3 个工具、无 `error`。
5. 同步更新 `office-worker/README.md`。

### 1.13 验证

静态与部署：

- `jq empty office-worker/mcp/office-worker.json`。
- `scripts/deploy.sh office-worker --dry-run` 输出不含 README，占位符全部有值。
- 部署后 `agent.md` 中不再出现 `__DOC_LINK_TEMPLATE__`；`mcp/office-worker.json` 中不再出现任何 `__VAR__`。

运行期：

- `GROOT_SESSION=<cookie> tests/smoke.sh office-worker`：健康检查、工具清单、Skill 清单、一次真实对话。
- 三条真实用例（`GROOT_API_KEY=<key>`）：
  1. Word：`把下面内容生成 Word：<三段文字>` → 回复里的文件名是可点链接，链接地址与 `DOC_LINK_TEMPLATE` 一致；`~/.groot/output/<文件名>` 存在，文件大小与工具返回的 `bytes` 一致。
  2. Excel：`把下面表格生成 Excel：A,B\n1,2` → `.xlsx` 可打开、表头与数据正确、数字是数值格式。
  3. PDF：`把下面内容生成 PDF 报告：<内容>` → `.pdf` 可打开、中文正常、页脚是中文页码。
- 用 `curl` 按 1.7.3 的链接取一次文件（插件已部署时）：`GET /plugins/file-download?file=<文件名>`，确认 200、`Content-Disposition` 里的文件名正确。
- 失败用例：内容为空时先追问；要求 PPTX 时明确说明不支持。

没有凭证时只做静态校验与部署，健康与对话层必须标注"跳过"。

### 1.14 安全约束

- 仓库与部署文件里不出现任何密钥；下载链接模板只含域名，不含令牌。
- MCP 只挂 `office-worker`，不挂 `cmd-exec` / `file-system`，Agent 不能执行命令。
- `OFFICE_WORKER_ALLOWED_DIR` 只锁**写盘**范围；MCP 的 `template_html`、`template_docx`、`theme` 参数接受任意可读路径，进程能读取 Groot 运行账号可读的文件。提示词要求模板只用仓库内置文件、主题只传名称，但这只是行为约束，不是安全边界。需要强隔离时改为容器部署、只挂载输出目录。
- Agent 不输出磁盘绝对路径，避免泄露服务器目录结构。
- 生成内容只来自用户提供或上游结果，不编造事实。
- 文件级访问控制不在 Agent 或插件内：由第三方后端校验终端用户可以下载哪个文件；随机后缀只降低被猜中的概率。

## 二、迭代说明

### 2.1 变更范围

本仓库新增 Agent `office-worker`（`agent.md`、3 个 Skill、1 个 PDF 模板、1 个 MCP 配置、1 份 README），并扩展 `scripts/deploy.sh` 的占位符渲染范围。`file-download` 插件由外部实现，不属于本次变更。

### 2.2 方案取舍

| 决策 | 选择 | 备选与代价 |
|---|---|---|
| 职责范围 | 只做文档生产 | 一条龙分析：需委派 `researcher`（结果默认 8000 字截断）或内置搜索工具（复制一套 MCP，上下文与失败面变大） |
| PDF 引擎 | WeasyPrint + 仓库模板 | LibreOffice 转换：本机未安装，且需先有 Office 文件再转，链路更长 |
| 链接生成 | Agent 按 `DOC_LINK_TEMPLATE` 拼完整 URL | 平台自行拼接：前端若原样渲染回复就点不了；代价是换客户要改一个配置变量 |
| 工具集 | 3 个工具的白名单 | 放开全部 30 个：上下文占用约 2550 token，且暴露越界工具 |
| 输出目录 | MCP 进程 cwd，由配置指定；模型只传文件名 | 在提示词里给绝对路径：模型需要记路径，配置与提示词两处重复 |
| 平铺存储 | 文件平铺，与插件一致 | 按天分目录：插件只接受文件名，子目录无法表达 |
| 文件名唯一性 | 日期 + 主题 + 8 位后缀 | 只用主题：平铺目录下同名会覆盖；后缀同时降低枚举风险 |
| 日期来源 | 调用方在请求里给出 | 用 `cmd-exec` 跑 `date`：多一个可执行 MCP，安全面变大；让模型猜：不可靠 |
| Excel 图表 | 首版不支持 | 支持但静默失败：无法判断是否生成，容易误导用户 |

### 2.3 与既有 Agent 的关系

- `researcher`：可作为上游，产出带来源的报告文本，再交给 `office-worker` 排版。两者不互相委派。
- `weather`：无关系，不共享 MCP 与 API。
- `groot`（默认 Agent）：可把"分析并成文"拆成两次调用（先 `researcher`，再 `office-worker`），由调用方编排。

### 2.4 风险

- **模型 JSON 结构出错**：`blocks_json` / `sheets_json` / `data_json` 是字符串参数，格式错误会导致业务失败。靠 Skill 示例、单次重试与简化提示降低概率。
- **模板变量缺失即失败**：`StrictUndefined` 下，模板漏写一个默认值就会让整次 PDF 渲染失败。模板必须逐字段写默认值。
- **扁平目录只增不减**：v1 不自动清理，磁盘占用会随使用持续增长；删除由部署方决定，文件名带日期前缀，便于按前缀定位与手工删除。
- **同名覆盖**：平铺目录下重名直接覆盖；8 位后缀是唯一防线，若模型生成的随机串重复，旧文件会被替换。
- **日期依赖调用方**：平台不传日期时只能追问，自动化流程会多一轮交互；日期错了会影响文件名排序与按前缀查找。
- **依赖进程工作目录**：`/bin/sh -c` 的 `cd` 未生效、目录不可写或启动失败时，所有相对路径都会被 `safe_out()` 拒绝；`/bin/sh` 方案只适用于 Linux / macOS。
- **WeasyPrint 环境依赖**：Pango / Cairo 缺失会导致 PDF 不可用，Word / Excel 不受影响。
- **MCP 可读任意可读文件**：模板与主题参数接受任意路径，写盘闸门管不住读；提示词约束不是安全边界，强隔离需要容器化部署并只挂载输出目录。
- **MinIO 模式不兼容**：Agent 只写本地磁盘；插件若用桶模式，需要额外同步机制。
- **文件可枚举**：随机后缀降低概率，最终防线在第三方后端。
- **中文文件名与 URL**：链接里保持 UTF-8，依赖浏览器与服务端正确处理；个别老客户端可能需手工编码。
- **MCP 超时**：大文档生成可能超过部署版本的默认限制；`timeout_seconds` 在支持它的 Groot 版本上可调到 300 秒。

### 2.5 未决事项

- `file-download` 用磁盘目录模式还是 MinIO 桶模式；桶模式需要部署方补同步链路。
- 是否支持 PPTX（`create_pptx` 已具备，只需加白名单与 Skill）。
- 是否改成一条龙（挂 `researcher` 或搜索工具）；取决于第三方平台是否会直接发"分析并生成"的请求。
- `DOC_LINK_TEMPLATE` 的最终形态（路径式还是查询串式）由客户平台确认。
- 是否需要读取既有 Office 文件（`read_office`）做二次加工。
- 日期是否改为由 `cmd-exec` 获取，以摆脱对调用方的依赖。
- Excel 图表是否支持：当前 `charts` 静默失败，需先验证再开放。

# office-worker — 文档生成助手 使用手册

把这份 Agent 从仓库部署到本机 Groot，读这一份文件就够了：要准备什么、要配哪些变量、怎么部署、怎么确认装好了。

## 1. 这是什么 / 什么时候用

`office-worker` 把已经确定的内容排版成文件：Word `.docx`、Excel `.xlsx` 或 PDF，写入输出目录并返回可点击的文件名链接。

它只做“内容 → 文件”的转换，不做分析、不联网查资料、不判断事实真伪；内容不足时会先追问。

适合交给它的问题：

- "把上面这段分析整理成 Word。"
- "把这组数据做成一个 Excel，第一张表明细，第二张表汇总。"
- "把这份结论文档做成 PDF。"

不属于它的范围：PPT、图片、CSV、读取用户上传的 Office 原件、删除或移动文件、Excel 图表。问这些它会说明不支持。

## 2. 前置依赖

| 依赖 | 要求 | 获取方式 |
|------|------|----------|
| Groot | 能正常启动、`/web/health` 可访问；`/chat/completions` 路径不带 `/v1` | <https://github.com/zfd81/groot.git>；安装与启动见其 README |
| office-worker-mcp | 装在独立 Python 虚拟环境里，可执行文件路径写入 `OWI_BIN` | `pip install "office-worker-mcp[pdf]"`，包在 PyPI |
| WeasyPrint 原生库 | Pango / Cairo | macOS：`brew install pango cairo`；Linux：安装发行版对应包 |
| 中文字体 | macOS 自带 PingFang；Linux 需要 Noto CJK | Linux：`apt install fonts-noto-cjk`；缺失会导致 PDF 中文变方框 |
| file-download 插件 | 磁盘目录模式，读取根目录与 `DOC_OUTPUT_DIR` 一致 | 由部署方实现与部署，契约见 `docs/superpowers/specs/2026-12-14-office-worker-agent-design.md` |
| 外部账号 / 密钥 | 仅需 Groot API Key（调 `/chat/completions`、`/models`） | Groot Web 界面「设置 → API Keys」创建 |
| 模型 | 能稳定输出 JSON 字符串参数（`blocks_json` / `sheets_json` / `data_json`）；`agent.md` 未指定 `model` 时用平台默认 | Groot Web 界面配置 |
| Python 插件 | `file-download`（下载链路需要，见上） | 插件自己的 README |
| 网络 | 本机可访问 `$GROOT_URL` | 本地回环地址即可 |

不需要 LibreOffice：PDF 由 WeasyPrint 直接渲染，`convert_to_pdf` 不在工具白名单里。

## 3. 包含的资产

| 类型 | 名称 | 说明 |
|------|------|------|
| Agent 定义 | `agent.md` | 角色、工具、固定约定、回复格式、失败处理 |
| Skill | `make-word` | Word 块结构与调用步骤 |
| Skill | `make-excel` | Excel sheet 结构与调用步骤 |
| Skill | `make-pdf` | PDF 模板、数据填充与调用步骤 |
| 模板 | `skills/make-pdf/templates/report.html` | 中文报告模板（CJK 字体、中文页脚、HTML 转义） |
| MCP | `office-worker` | `mcp/office-worker.json` 的 stdio 配置，3 个工具（`create_word`、`create_excel`、`render_document`） |
| API 定义 | 无 | 本 Agent 不包含 API 定义或 Python 插件代码 |

## 4. 配置

所有配置写在工作区根唯一的本机文件 `.groot-dev.yaml` 里（扁平 YAML，`KEY: value`，已 git 忽略，不要提交）。工作区未初始化时，在工作区根目录运行 `bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""`，生成 `.groot-dev.yaml` 与 `./gd`；在工作区根执行 `eval "$(./gd env)"` 后变量在当前 shell 可用。

| 变量 | 含义 | 怎么获取 | 必填 |
|------|------|----------|------|
| `GROOT_HOME` | 本机 Groot 工作目录 | 你的 Groot 实例 home，如 `~/.groot` | 是 |
| `GROOT_URL` | 本机 Groot 访问地址 | 如 `http://localhost:8080` | 是 |
| `GROOT_API_KEY` | 调 `/chat/completions`、`/models` 的 Key | Groot Web 界面「设置 → API Keys」创建 | 是 |
| `GROOT_SESSION` | 浏览器 `/ui/` 登录后的 Web 会话 Cookie，供 `./gd agent smoke` Web 层核对 `/web/tools`、`/web/skills` | 登录后从浏览器复制；环境变量 `GROOT_SESSION=<cookie>` 优先，也可写本机 `.groot-dev.yaml`；不要写进仓库文件或 Agent 资产 | 否（不设则 Web 层跳过） |
| `OWI_BIN` | `office-worker-mcp` 可执行文件绝对路径 | 虚拟环境里的 `<venv>/bin/office-worker-mcp` | 是 |
| `DOC_OUTPUT_DIR` | 文档输出根目录，文件平铺 | 与 `file-download` 插件的磁盘读取根目录一致，如 `~/.groot/output` | 是 |
| `DOC_LINK_TEMPLATE` | 第三方下载地址模板，必须包含 `{file}` | 客户平台提供的下载网关地址，或直连本机 Groot 的 `file-download` 插件：`http://<groot 地址>/plugins/file-download?filename={file}` | 是 |

`DOC_LINK_TEMPLATE` 是唯一需要按客户改的地方；Agent 不内置任何域名。部署时它会被渲染进 `agent.md` 与 `skills/*/SKILL.md`，所以改完要重新部署并重启 Groot。

若第三方平台把请求透传到本工作区外的 `file-download` 插件：该插件的查询参数名是 `filename`（不是 `file`），模板写成 `http://<groot 地址>/plugins/file-download?filename={file}`；同时 `DOC_OUTPUT_DIR` 必须与插件的磁盘读取根目录（或 MinIO 桶）一致，否则链接返回 404。

插件侧的部署前提（详见插件仓库的 README）：

- 插件配置的磁盘根目录必须是**已存在**的目录，并与 `DOC_OUTPUT_DIR` 指向同一目录。
- Groot 的插件权限配置里要有该插件的 `detail` 权限，否则 Groot 返回 403。
- 改插件配置或代码后要重新发布插件并重启 Groot：插件不热加载，宿主目录里的手工改动会被下次发布覆盖。
- 链接里的中文与特殊字符由浏览器或网关按 URL 编码；Agent 返回文件名原值，不要手工百分号编码，也不要重复编码。

> **凭证只填本机 `.groot-dev.yaml`，不要写进仓库任何文件、日志或对话记录。** 本文档中出现的 `<your-groot-api-key>` 只是占位符。

## 5. 部署步骤

### 安装 office-worker-mcp

```bash
python3 -m venv ~/.groot/venvs/office-worker
~/.groot/venvs/office-worker/bin/pip install --upgrade pip
~/.groot/venvs/office-worker/bin/pip install "office-worker-mcp[pdf]"
~/.groot/venvs/office-worker/bin/owi doctor
```

`owi doctor` 的预期结果：`core_ready: true`；`render_document.active: true`（WeasyPrint 可用）；`convert_to_pdf.active: false`（没装 LibreOffice，正常，本 Agent 不用它）。Python 3.9+ 即可。

### 部署到 Groot

在工作区根目录执行，按顺序：

```bash
# 1) 准备本机配置 .groot-dev.yaml（首次使用先初始化工作区）：
#    在工作区根目录运行 bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""
#    或参考技能目录 templates/config.example.yaml 手工创建 .groot-dev.yaml 并按第 4 节补变量（不写真实值）
#    .groot-dev.yaml 含 GROOT_HOME / GROOT_URL / GROOT_API_KEY 三项（API Key 在 Groot Web 界面「设置 → API Keys」创建）
#    按第 4 节补齐 OWI_BIN、DOC_OUTPUT_DIR、DOC_LINK_TEMPLATE；该文件已 git 忽略，不要把真实值写进仓库、日志或手册
eval "$(./gd env)"                  # 载入 GROOT_HOME / GROOT_URL / GROOT_API_KEY 到当前 shell

# 2) 静态校验（无凭证，先拦住格式/占位符/手册问题）
./gd agent check office-worker

# 3) 部署预演：确认占位符都能渲染、同步清单符合预期
./gd agent deploy --dry-run office-worker

# 4) 正式部署
./gd agent deploy office-worker
```

预期结果：

- 第 2 步输出 `[PASS]` 行与 `结果: 通过`，无 `[FAIL]`。
- 第 3 步不写文件；输出 `[dry-run] 将部署 Agent: office-worker -> ...` 与 rsync 预览清单，`README.md` 不在清单里。
- 第 4 步输出 `已部署 Agent: office-worker -> ...` 并打印生效方式提示；部署会把 `agent.md`、`mcp/*.json` 与 `skills/*/SKILL.md` 里的占位符渲染成 `.groot-dev.yaml` 的值。
- `agents/office-worker/README.md` 是仓库侧文档，不随部署发布。

### 重启 Groot（部署后必须执行）

`agent.md` 与 `mcp/` 只在 Groot 启动时读取，部署后需要重启；`skills/` 下一次请求即生效。本技能的脚本不会自动重启 Groot。重启前确认没有正在进行的会话，任选一种方式：

```bash
eval "$(./gd env)"
# 方式 A（推荐）：打开 $GROOT_URL/ui/ 登录 Web 界面 → 设置 → 集群管理 → 重启
# 方式 B：命令行重启本机监督模式实例（端口 8080 按实际调整）
groot -p 8080 status                    # 查看状态与工作进程 PID
ps -o ppid= -p <工作进程 PID>           # 输出即监督进程 PID（工作进程的父进程）
kill -TERM <监督进程 PID>               # 等待旧进程退出
groot                                   # 按平时的启动方式重新启动（受监督模式会自动拉起工作进程）
until curl -s "$GROOT_URL/web/health" | jq -e '.status == "healthy"' >/dev/null; do sleep 1; done
curl -s "$GROOT_URL/web/health" | jq '.status'
```

## 6. 验证

在工作区根执行；使用 `$GROOT_URL` / `$GROOT_API_KEY` 前先在当前 shell 执行 `eval "$(./gd env)"` 载入变量。

**① 静态校验（无凭证）与部署后占位符检查**

```bash
./gd agent check office-worker
eval "$(./gd env)"
grep -rn '__[A-Z][A-Z0-9_]*__' "$GROOT_HOME/agents/office-worker/" || echo "无未渲染占位符"
```

成功：`[PASS]` 行与 `结果: 通过`；输出“无未渲染占位符”。

**② 健康检查（免认证）**

```bash
eval "$(./gd env)"
curl -s "$GROOT_URL/web/health" | jq '.checks.mcp_servers'
```

成功：`.checks.mcp_servers.status` 为 `healthy`，列出的 MCP 都**没有** `error` 字段。`/web/health` 报告的是默认 `groot` Agent 的 MCP，不列出 `office-worker` 的 MCP；验证本 Agent 的 MCP 与工具以第 ③ 步冒烟的 API 层为准，带 Web Cookie 时也可用 `GET /web/tools`（请求头 `X-Agent-Name: office-worker`）确认 `office-worker` 有 3 个工具（`create_word`、`create_excel`、`render_document`）。

**③ 冒烟（API 层需要 `GROOT_API_KEY`，Web 层需要 `GROOT_SESSION`）**

```bash
./gd agent smoke office-worker
```

- 健康层免认证；API 层调用 `GET /models` 与 `POST /chat/completions`（`agent_name=office-worker`）；Web 层用 `GROOT_SESSION` 核对 `GET /web/tools`、`GET /web/skills`（`X-Agent-Name: office-worker`）。
- 缺凭证时对应层打印「跳过」，实际输出 `结果: 部分通过（跳过 N 层：<层名列表>；跳过不等于通过）` 并退出 0；跳过不等于通过，补上凭证再跑，全部层执行且通过才是 `结果: 通过`，任一层失败输出 `结果: 失败` 并退出 1。
- 设置 Web 层凭证：从浏览器 `/ui/` 登录后复制 Web 会话 Cookie，用环境变量 `GROOT_SESSION=<cookie>` 或写入本机 `.groot-dev.yaml`（不要写进仓库文件或 Agent 资产）后重跑：

```bash
GROOT_SESSION="<你的 Web 会话 Cookie>" ./gd agent smoke office-worker
```

**④ 真实对话（请求路径不带 `/v1`）**

```bash
eval "$(./gd env)"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"user":"manual-verify","agent_name":"office-worker","messages":[{"role":"user","content":"今天是 2026-12-29。把下面内容生成 Word，标题为《示例报告》：第一段内容。第二段内容。"}]}' | jq -r '.choices[0].message.content'
```

成功：HTTP 200，回复里的文件名本身就是可点击链接，文件名以 `yyyyMMdd` 开头、扩展名是 `docx` / `xlsx` / `pdf`，且 `$DOC_OUTPUT_DIR/<文件名>` 存在；响应还带 `session_id` 与 `id` 字段。再分别用 Excel、PDF 请求各做一次，确认文件可打开、中文正常、页脚为“第 1 页 / 共 N 页”。

实际回复样例（脱敏；日期与随机后缀每次可能不同）：

```text
已生成《示例报告》。

[20261229-示例报告-b7e4a1c9.docx](http://localhost:8080/plugins/file-download?filename=20261229-示例报告-b7e4a1c9.docx)
```

模型生成内容可能措辞不同，但必须保持“文件名即链接”的结构。

**⑤ 下载链路（插件已部署时）**

```bash
eval "$(./gd env)"
curl -sS -G -D- -o /tmp/dl-check.docx \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  --data-urlencode "filename=<文件名>" \
  "$GROOT_URL/plugins/file-download"
```

成功：`200`，`Content-Disposition` 里的文件名正确，落盘文件与源文件大小一致。

没有凭证时只能做 ① 与静态校验；②③④⑤ 必须标注“跳过”，不能当“通过”。

## 7. 生效方式与常见故障

| 改动 | 生效方式 |
|------|----------|
| `agent.md`（含 `description`、`agents`） | 部署后重启 Groot 才生效 |
| `mcp/*.json` | 部署后重启 Groot 才生效 |
| `skills/*/SKILL.md` 及辅助文件 | 部署后下一次请求即生效，无需重启（Groot 每次请求实时扫描） |
| `DOC_LINK_TEMPLATE`、`DOC_OUTPUT_DIR` 等渲染进 `agent.md`/`mcp/*.json`/`SKILL.md` 的变量 | 改 `.groot-dev.yaml` 后重新 `./gd agent deploy office-worker`，再重启 Groot |
| `README.md` | 仅仓库文档，不部署，不影响运行 |

常见故障：

| 现象 | 原因 | 处理 |
|------|------|------|
| 部署报 `未定义的配置变量:` 或 `配置变量为空:` | `.groot-dev.yaml` 没填 `OWI_BIN`、`DOC_OUTPUT_DIR` 或 `DOC_LINK_TEMPLATE` | 按第 4 节补齐后重新 `./gd agent deploy office-worker` |
| `/web/tools`（Web Cookie + `X-Agent-Name: office-worker`）里没有 `office-worker` 工具，或 Groot 日志报 MCP 启动错误 | `OWI_BIN` 路径不对、文件不可执行，或虚拟环境依赖缺失 | 按第 5 节安装后确认 `owi doctor`，把 `OWI_BIN` 改为绝对路径并重启 Groot |
| `/web/health` 的 MCP `tools_count: 0` 且带 `error` | MCP 的 `command` 渲染路径不可执行，或该 MCP 依赖的配置变量/共享目录/外部组件缺失 | 按 MCP 报错修正路径或补齐变量/环境后重启 Groot |
| 工具清单里没有 office-worker / 少于 3 个工具 | MCP 启动失败或未重启 Groot | 用 `/web/tools`（Web Cookie + `X-Agent-Name: office-worker`）与 Groot 日志核对；确认 `isActive: true` 且重启了 Groot |
| `status: "error"`，含 `fuera del directorio permitido` | 写盘越界 | 检查 MCP `args` 的 `cd` 目录与 `DOC_OUTPUT_DIR` 是否一致，以及部署后占位符是否已渲染 |
| `status: "error"`，含 `weasyprint` | WeasyPrint 或 Pango/Cairo 缺失 | 按第 5 节安装后重启 Groot；可先让 Agent 出 Word 版本 |
| 回复里文件名日期不对 | 请求没有带“今天是 YYYY-MM-DD” | 第三方平台应在 `system` 消息里补上，或由用户消息写明日期 |
| 生成失败提示结构错误 | 模型给出的 `blocks_json` / `sheets_json` / `data_json` 不合法 | Agent 会重试一次；仍失败时让它简化内容 |
| 下载 404 `file_not_found` | 文件不在插件根目录：插件磁盘根目录与 `DOC_OUTPUT_DIR` 不一致、文件已被清理，或根目录里是符号链接 | 对齐插件根目录与 `DOC_OUTPUT_DIR`；不要放符号链接 |
| 下载 400 `invalid_request` | 文件名含 `/`、`\`、控制字符，以 `.` 开头，或超过 255 字节 | 检查回复里的文件名是否被改动 |
| 下载 400 `Invalid HTTP request received` | 调用方把中文直接塞进 URL、没有 URL 编码 | 网关或 HTTP 客户端必须先对 `filename` 做 URL 编码（浏览器点击链接会自动编码） |
| 下载 503 `插件 file-download 未就绪` / `文件存储暂不可用` | 插件配置、依赖或存储不可用 | 由部署方按插件手册修复；客户端可重试，不要重新生成文档 |
| 调用返回 401 | `GROOT_API_KEY` 缺失或无效，或请求路径写成了 `/v1/chat/completions` | 在 Groot Web 界面重新创建 Key，更新 `.groot-dev.yaml` 的 `GROOT_API_KEY`，确认请求头 `Authorization: Bearer <your-groot-api-key>` 且路径不带 `/v1` |
| 回答没有按 Skill 步骤 | Skill 未加载或未部署，或被调用方 system 消息覆盖 | 确认已执行 `./gd agent deploy office-worker`，`skills/<name>/SKILL.md` 的 `name` 与目录一致；带 Web Cookie 时用 `/web/skills` 核对清单 |
| 改了 `agent.md` 但行为没变 | `agent.md` 只在启动时读取，未重启 Groot | 重启 Groot 后再试；`skills/` 改动下一次请求即生效 |

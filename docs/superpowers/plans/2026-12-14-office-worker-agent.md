# office-worker Agent Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 新增 `office-worker` Agent：把给定内容排版成 Word / Excel / PDF，写入扁平输出目录，并在回复中用文件名本身作为可点击的下载链接。

**Architecture:** Agent 侧只挂一个 stdio MCP（office-worker-mcp），白名单 3 个创建工具；PDF 通过仓库内置 Jinja 模板 + WeasyPrint 渲染。MCP 用 `/bin/sh -c` 把进程工作目录固定到 `DOC_OUTPUT_DIR`，模型只传文件名。链接地址由部署时渲染的 `DOC_LINK_TEMPLATE` 决定。为支持这一点，`scripts/deploy.sh` 的占位符渲染范围从 `mcp/*.json` 扩展到 `agent.md` 与 `skills/*/SKILL.md`。

**Tech Stack:** Markdown 资产（agent.md / SKILL.md）、Bash（部署与校验脚本）、office-worker-mcp 0.9.8（PyPI，Python venv）、WeasyPrint、Jinja2。

**Spec:** `docs/superpowers/specs/2026-12-14-office-worker-agent-design.md`

## Global Constraints

- Agent 名与目录名：`office-worker`（字母开头，仅字母/数字/`_`/`-`，≤31 字符，不为 `groot`）。
- Agent 定义 frontmatter：`description` 非空；`agents: []`。
- MCP 工具白名单恰好 3 个：`create_word`、`create_excel`、`render_document`。
- 文件平铺写入 `DOC_OUTPUT_DIR`（默认 `~/.groot/output`），**v1 不自动清理**。
- 文件名：`<yyyyMMdd>-<主题>-<后缀>.<ext>`；扩展名仅 `docx` / `xlsx` / `pdf`；主题保留中文、最长 40 字符；后缀取 `请求号` 前 8 位或 8 位小写十六进制随机串。
- 日期只来自调用方的 `system` 消息（`今天是 YYYY-MM-DD`）或用户原话；都没有就问，**禁止猜测**。
- 模型调用工具时 `out_path` **只传文件名**，不拼目录、不传绝对路径。
- 主题固定 `corporate-blue`。
- 链接：`agent.md` 中用占位符 `__DOC_LINK_TEMPLATE__`；部署时按 `gagents.yaml` 的 `DOC_LINK_TEMPLATE` 渲染；`{file}` 替换为文件名原值（UTF-8，不手工百分号编码）；**文件名本身是链接文本**，不另起"下载"行。
- PDF 模板必须满足：Jinja `StrictUndefined` 下所有变量有默认值；用户文本用 `|e` 转义；页脚为中文 `第 X 页 / 共 Y 页`；字体栈含 `PingFang SC`、`Hiragino Sans GB`、`Noto Sans CJK SC`。
- 仓库中不出现密钥与机器绝对路径：`gagents.yaml` 已 git 忽略，仓库只提交 `gagents.yaml.example`；MCP/Agent 文件只用 `__VAR__` 占位符。
- Git：直接在 `master` 工作，不建分支/worktree；**每一步都不自动 commit**，所有提交等用户明确要求。
- 验证口径：`jq empty` → `bash tests/deploy-render.sh` → `bash tests/office-worker-assets.sh` → `bash tests/office-worker-template.sh` → `scripts/deploy.sh office-worker --dry-run` → 部署 → 重启后 `/web/tools`（3 个工具）→ `GROOT_API_KEY=<key> tests/smoke.sh office-worker` → 三条真实对话。没有凭证的层必须标注"跳过"，不能当"通过"。

## Review Focus

- **`out_path` 越界（绝对路径指向输出目录外）** → `safe_out()` 拒绝，生成失败；**带子目录不会被拒绝**，但插件按平铺文件名查找，会产生死链。测试：`tests/office-worker-assets.sh` 检查 `agent.md` 写明"只传文件名"与"不得包含 `/` 或 `\`"。
- **PDF 数据缺字段** → `StrictUndefined` 让整次渲染失败。测试：`tests/office-worker-template.sh` 用空对象 `{}` 渲染模板必须成功。
- **PDF 文本含 `<` / `&`** → `autoescape=False` 会把内容当 HTML，可能破坏版式或注入。测试：模板测试用 `<script>` 当标题，断言输出为 `&lt;script&gt;`。
- **Excel 工作表名超 31 字符或含 `[ ] : * ? / \`** → openpyxl 抛错。测试：assets 脚本检查 `make-excel` 写明该限制。
- **文件名含 `/`、`..` 或与已有文件重名** → 路径被拒或旧文件被覆盖。测试：assets 脚本检查 `agent.md` 写明非法字符清单与"后缀保证唯一"。

## File Structure

| 文件 | 责任 |
|---|---|
| `scripts/deploy.sh`（改） | 渲染范围扩到 `agent.md` 与 `skills/*/SKILL.md`；预检覆盖这些文件 |
| `tests/deploy-render.sh`（改） | 覆盖 agent/skill 渲染、缺变量中止、README 不渲染 |
| `gagents.yaml.example`（改） | 新增 `OWI_BIN`、`DOC_OUTPUT_DIR`、`DOC_LINK_TEMPLATE` |
| `office-worker/mcp/office-worker.json` | stdio MCP 配置；`/bin/sh -c` 固定 cwd；3 工具白名单 |
| `office-worker/agent.md` | 角色、工具、固定约定、流程、回复格式、失败处理、约束 |
| `office-worker/skills/make-word/SKILL.md` | Word 块结构与调用步骤 |
| `office-worker/skills/make-excel/SKILL.md` | Excel sheet 结构与调用步骤 |
| `office-worker/skills/make-pdf/SKILL.md` | PDF 模板选择与数据填充步骤 |
| `office-worker/skills/make-pdf/templates/report.html` | 中文报告模板 |
| `office-worker/README.md` | 使用手册（部署时排除） |
| `tests/office-worker-assets.sh`（新） | 资产静态校验（JSON、占位符、frontmatter、关键规则） |
| `tests/office-worker-template.sh`（新） | 用 venv 的 jinja2 渲染模板，覆盖空数据与转义 |

---

### Task 1: 部署脚本渲染 agent.md 与 SKILL.md

**Files:**
- Modify: `scripts/deploy.sh`
- Test: `tests/deploy-render.sh`

**Interfaces:**
- Consumes: 现有 `render()`、`preflight()`、`RSYNC`、`selected` 数组。
- Produces: 部署后 `$GROOT_HOME/agents/<name>/agent.md` 与 `skills/*/SKILL.md` 中的 `__VAR__` 被渲染；预检阶段缺变量即中止，且不写任何目标文件。

- [ ] **Step 1: 先改测试（预期失败）**

在 `tests/deploy-render.sh` 的 `setup_case` 中：

```bash
printf -- '---\ndescription: demo agent\n---\n\n链接模板: __GROOT_URL__\n' > "$repo/demo/agent.md"
printf -- '---\nname: demo-skill\ndescription: demo\n---\n\n目录: __API_DIR__\n' > "$repo/demo/skills/demo-skill/SKILL.md"
printf '# 技能说明\n__API_DIR__\n' > "$repo/demo/skills/demo-skill/README.md"
```

在场景 1 增加断言：

```bash
grep -q "链接模板: http://127.0.0.1:9999" "$case1/groot/agents/demo/agent.md" \
  || { echo "FAIL: agent.md 未渲染 __GROOT_URL__" >&2; fail=1; }
grep -q "目录: $case1/api" "$case1/groot/agents/demo/skills/demo-skill/SKILL.md" \
  || { echo "FAIL: SKILL.md 未渲染 __API_DIR__" >&2; fail=1; }
grep -q '__API_DIR__' "$case1/groot/agents/demo/skills/demo-skill/README.md" \
  || { echo "FAIL: skills 下的 README.md 被误渲染" >&2; fail=1; }
grep -q '__GROOT_URL__' "$case1/repo/demo/agent.md" \
  || { echo "FAIL: 仓库源 agent.md 被修改" >&2; fail=1; }
```

在场景 2（删掉 `GROOT_URL`）增加断言：

```bash
[[ ! -f "$case2/groot/agents/demo/agent.md" ]] \
  || { echo "FAIL: 预检失败后仍写出了 agent.md" >&2; fail=1; }
```

- [ ] **Step 2: 运行测试确认失败**

Run: `bash tests/deploy-render.sh`
Expected: FAIL，至少出现 "agent.md 未渲染" 或 "预检失败后仍写出了 agent.md"。

- [ ] **Step 3: 修改 `scripts/deploy.sh`**

扫描 Agent 时同时收集资产源文件（与 `mcp_sources` 并列）：

```bash
asset_sources=()
# 在 for dir in "$ROOT"/*/ 的循环内，selected+=("$dir") 之后：
[[ -f "$dir/agent.md" ]] && asset_sources+=("$dir/agent.md")
for f in "$dir"skills/*/SKILL.md; do
  [[ -f "$f" ]] && asset_sources+=("$f")
done
```

把预检从"仅 mcp_sources"改为两段（避免空数组在 bash 3.2 的 `set -u` 下展开报错）：

```bash
if (( ${#mcp_sources[@]} > 0 )); then
  preflight "${mcp_sources[@]}" || { echo "部署已中止：先补齐 gagents.yaml" >&2; exit 1; }
fi
if (( ${#asset_sources[@]} > 0 )); then
  preflight "${asset_sources[@]}" || { echo "部署已中止：先补齐 gagents.yaml" >&2; exit 1; }
fi
```

在 rsync 之后、渲染循环中追加 agent.md 与 SKILL.md（README 不在渲染范围）：

```bash
for f in "$GROOT_HOME/agents/$name/agent.md" "$GROOT_HOME/agents/$name"/skills/*/SKILL.md; do
  [[ -f "$f" ]] && render "$f"
done
```

- [ ] **Step 4: 运行测试确认通过**

Run: `bash tests/deploy-render.sh`
Expected: `结果: 通过`。

- [ ] **Step 5: 回归现有部署**

Run: `scripts/deploy.sh --dry-run`
Expected: 正常列出 rsync 计划，无预检错误。

- [ ] **Step 6: 停止点**

不提交；等用户明确要求后再 commit。

---

### Task 2: 配置变量、MCP 配置与资产校验脚本

**Files:**
- Modify: `gagents.yaml.example`
- Create: `office-worker/mcp/office-worker.json`
- Create: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: Task 1 的渲染机制。
- Produces: 变量 `OWI_BIN`、`DOC_OUTPUT_DIR`、`DOC_LINK_TEMPLATE`；可被 `/web/tools` 发现的 3 个工具。

- [ ] **Step 1: 先写校验脚本（预期失败）**

创建 `tests/office-worker-assets.sh`，`set -euo pipefail`，`fail=0` 累积，最后打印 `结果: 通过` 或 `结果: 失败` 并以非零退出。检查项：

```bash
# 1) JSON 语法
jq empty office-worker/mcp/office-worker.json
# 2) MCP 关键字段
jq -e '.name == "office-worker" and .isActive == true and .type == "stdio"' office-worker/mcp/office-worker.json
jq -e '.command == "/bin/sh"' office-worker/mcp/office-worker.json
jq -e '.env.OFFICE_WORKER_ALLOWED_DIR == "__DOC_OUTPUT_DIR__"' office-worker/mcp/office-worker.json
jq -e '[.tools[].name] | sort == ["create_excel","create_word","render_document"]' office-worker/mcp/office-worker.json
grep -q '__OWI_BIN__' office-worker/mcp/office-worker.json
grep -q '__DOC_OUTPUT_DIR__' office-worker/mcp/office-worker.json
# 3) 示例配置里有三个变量，链接模板含 {file}
grep -q '^OWI_BIN:' gagents.yaml.example
grep -q '^DOC_OUTPUT_DIR:' gagents.yaml.example
grep -q '^DOC_LINK_TEMPLATE:.*{file}' gagents.yaml.example
# 4) 仓库资产不写机器路径
! grep -rn '/Users/\|/Volumes/' office-worker
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-assets.sh`
Expected: FAIL（文件与变量不存在）。

- [ ] **Step 3: 增加配置变量**

在 `gagents.yaml.example` 追加（值只写占位/示例，不写真实机器路径）：

```yaml
# office-worker-mcp 可执行文件绝对路径（虚拟环境里的 console script）
OWI_BIN: "/absolute/path/to/office-worker-mcp"

# 文档输出根目录：必须与 file-download 插件磁盘模式的读取根目录一致
DOC_OUTPUT_DIR: "~/.groot/output"

# 第三方下载地址模板；{file} 由 Agent 替换为文件名（文件名即链接文本）
DOC_LINK_TEMPLATE: "https://docs.example.com/download?file={file}"
```

- [ ] **Step 4: 创建 MCP 配置**

`office-worker/mcp/office-worker.json` 内容：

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

- [ ] **Step 5: 本机配置与虚拟环境**

在**本机** `gagents.yaml`（不提交）补同样三个变量，`OWI_BIN` 填实际路径。然后：

```bash
python3 -m venv ~/.groot/venvs/office-worker
~/.groot/venvs/office-worker/bin/pip install --upgrade pip
~/.groot/venvs/office-worker/bin/pip install "office-worker-mcp[pdf]"
~/.groot/venvs/office-worker/bin/owi doctor
```

预期：`owi doctor` 显示 WeasyPrint 可用、`convert_to_pdf` 不可用（未装 LibreOffice）。

- [ ] **Step 6: 运行校验与预检**

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`。

Run: `scripts/deploy.sh office-worker --dry-run`
Expected: 预检通过；rsync 计划里不出现 `office-worker/README.md`。

- [ ] **Step 7: 停止点**

不提交。

---

### Task 3: Agent 定义 `agent.md`

**Files:**
- Create: `office-worker/agent.md`
- Modify: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: Task 2 的占位符与变量。
- Produces: 模型可见的系统提示词；`__DOC_LINK_TEMPLATE__` 由部署时渲染。

- [ ] **Step 1: 扩展校验脚本（预期失败）**

追加检查：

```bash
[[ -f office-worker/agent.md ]]
grep -q '^description: .\+' office-worker/agent.md
grep -q '^agents: \[\]' office-worker/agent.md
grep -q '__DOC_LINK_TEMPLATE__' office-worker/agent.md
grep -q '只传文件名' office-worker/agent.md
grep -q 'yyyyMMdd' office-worker/agent.md
grep -q 'corporate-blue' office-worker/agent.md
grep -q '请求号' office-worker/agent.md
grep -q 'status' office-worker/agent.md
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-assets.sh`
Expected: FAIL（`agent.md` 不存在）。

- [ ] **Step 3: 写 `office-worker/agent.md`**

Frontmatter：

```yaml
---
description: 文档生成助手：把给定内容排版成 Word、Excel 或 PDF，返回可点击下载的文件链接
agents: []
---
```

正文必须包含以下小节，内容以 Spec 1.7–1.11 为准：

1. `# 角色`：排版与落盘专家；内容由用户或上游提供；不做分析、不查资料。
2. `# 可用工具`：`create_word`、`create_excel`、`render_document` 各一句用途；说明格式细节按 Skill。
3. `# 固定约定`：
   - 日期：只取调用方 `system` 消息的 `今天是 YYYY-MM-DD` 或用户原话，都没有就问，不猜。
   - 文件名：`<yyyyMMdd>-<主题>-<后缀>.<ext>`；主题去非法字符（列出 `/ \ : * ? " < > |`）且 ≤40 字符、保留中文；后缀取 `请求号：<id>` 前 8 位或 8 位小写十六进制随机串；扩展名仅 `docx/xlsx/pdf`。
   - 输出：`out_path` **只传文件名**，不拼目录、不传绝对路径。
   - 链接：`__DOC_LINK_TEMPLATE__` 中把 `{file}` 替换成文件名；**文件名就是链接文本**，不另起"下载"行。
   - 主题固定 `corporate-blue`。
4. `# 工作流程`：识别格式 → 确认日期 → 核对内容 → 组织提纲 → 加载对应 Skill → 生成 → 校验 `status`/`bytes` → 回复；多格式共用提纲、逐个生成。
5. `# 回复格式`：给出 Markdown 链接示例，文件名即链接：
   ```markdown
   [20261214-营销分析报告-a1b2c3d4.docx](https://docs.example.com/download?file=20261214-营销分析报告-a1b2c3d4.docx)
   ```
   不输出 JSON、绝对路径、工具原始返回。
6. `# 失败处理`：`status: "error"` 与 `groot_tool_error` 分支；JSON 结构错误最多重试一次；不编造文件名或链接；内容不足先问；PPTX/图片/CSV 说明不支持。
7. `# 约束`：不删除、不列目录、不读文件、不执行命令；只写 `DOC_OUTPUT_DIR` 下的文档；不泄露服务器路径。

- [ ] **Step 4: 运行校验**

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`。

- [ ] **Step 5: 确认部署渲染**

Run: `scripts/deploy.sh office-worker --dry-run`
Expected: 通过。

- [ ] **Step 6: 停止点**

不提交。

---

### Task 4: Word Skill

**Files:**
- Create: `office-worker/skills/make-word/SKILL.md`
- Modify: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: `create_word(out_path, title, subtitle, blocks_json, theme)`；`out_path` 只传文件名。
- Produces: 模型在 Word 请求下加载的操作步骤与块结构。

- [ ] **Step 1: 扩展校验脚本（预期失败）**

加一个可递增的 Skill 清单检查（Task 5、6 各往数组里加一项）：

```bash
expected_skills=(make-word)
for skill in "${expected_skills[@]}"; do
  f="office-worker/skills/$skill/SKILL.md"
  [[ -f "$f" ]]
  grep -q "^name: $skill$" "$f"
  grep -q '^description: .\+' "$f"
done
grep -q 'create_word' office-worker/skills/make-word/SKILL.md
grep -q 'blocks_json' office-worker/skills/make-word/SKILL.md
grep -q '字符串' office-worker/skills/make-word/SKILL.md
grep -q 'bullet_list' office-worker/skills/make-word/SKILL.md
grep -q 'table' office-worker/skills/make-word/SKILL.md
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-assets.sh`
Expected: FAIL（Skill 不存在）。

- [ ] **Step 3: 写 `SKILL.md`**

Frontmatter：

```yaml
---
name: make-word
description: 当用户要求把内容整理成 Word 文档（.docx，如报告、纪要、说明、合同草案）时使用；按块结构调用 create_word 生成文件，并按 agent.md 的约定返回文件名与链接。
---
```

正文按此顺序写：

1. **准备内容**：不足先问；先列提纲。
2. **生成文件名**：按 agent.md 的命名规则，只取文件名。
3. **构造 `blocks_json`**：块类型表（`kicker`、`h1/h2/h3/subheading`、`p`（可带 `bold`/`italic`）、`bullet_list`（`items`）、`table`（`headers`/`rows`）、`callout/card`）；强调 `text` 必须是字符串、表格每行长度等于表头列数。
4. **调用示例**：给出完整工具调用，`blocks_json` 用带转义的 JSON 字符串，`out_path` 是文件名，`theme` 是 `corporate-blue`。
5. **校验**：只接受 `status == "ok"` 且 `bytes > 0`；`status == "error"` 按 agent.md 的失败分支处理。
6. **回复**：按 agent.md 的"文件名即链接"格式。

- [ ] **Step 4: 运行校验**

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`。

- [ ] **Step 5: 停止点**

不提交。

---

### Task 5: Excel Skill

**Files:**
- Create: `office-worker/skills/make-excel/SKILL.md`
- Modify: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: `create_excel(out_path, title, sheets_json, theme, auto_filter)`。
- Produces: 模型在 Excel 请求下加载的操作步骤与 sheet 结构。

- [ ] **Step 1: 扩展校验脚本（预期失败）**

把 `expected_skills` 改成 `(make-word make-excel)`，并追加：

```bash
grep -q 'create_excel' office-worker/skills/make-excel/SKILL.md
grep -q 'sheets_json' office-worker/skills/make-excel/SKILL.md
grep -q '31' office-worker/skills/make-excel/SKILL.md
grep -q '图表' office-worker/skills/make-excel/SKILL.md
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-assets.sh`
Expected: FAIL（`make-excel/SKILL.md` 不存在）。

- [ ] **Step 3: 写 `SKILL.md`**

Frontmatter：

```yaml
---
name: make-excel
description: 当用户要求生成 Excel 表格、台账、数据汇总或统计报表（.xlsx）时使用；按工作表、表头与行数据调用 create_excel。
---
```

正文必须覆盖：

1. 先把内容整理成"表"：每张表一个主题；首列放维度。
2. `sheets_json` 结构：`name`（≤31 字符，不能含 `[ ] : * ? / \`）、`headers`、`rows`、`auto_filter`；`rows` 每行长度等于表头列数。
3. 数字传数字类型（`1`、`1.5`），空值用 `null`，日期用 `YYYY-MM-DD` 文本。
4. 首表有 `title` 时自动生成封面，数据从第 6 行开始。
5. **首版不支持图表**：用户要图表时明确说明。
6. 完整调用示例（`sheets_json` 为 JSON 字符串，`out_path` 只传文件名，`theme` 为 `corporate-blue`）。
7. 失败分支与回复格式同 agent.md。

- [ ] **Step 4: 运行校验**

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`（`make-pdf` 尚未加入检查）。

- [ ] **Step 5: 停止点**

不提交。

---

### Task 6: PDF Skill、模板与模板测试

**Files:**
- Create: `office-worker/skills/make-pdf/SKILL.md`
- Create: `office-worker/skills/make-pdf/templates/report.html`
- Create: `tests/office-worker-template.sh`
- Modify: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: `render_document(template_html, out_path, data_json, theme, design_mode)`；Skill 的 BaseDirectory。
- Produces: `report.html` 接受 Spec 1.9.3 的 `data_json` 契约；空对象也能渲染。

- [ ] **Step 1: 先写模板测试（预期失败）**

创建 `tests/office-worker-template.sh`：

```bash
VENV_PY="${OWI_VENV_PY:-$HOME/.groot/venvs/office-worker/bin/python}"
[[ -x "$VENV_PY" ]] || { echo "缺少 office-worker venv: $VENV_PY" >&2; exit 2; }
"$VENV_PY" - <<'PY'
import sys
from jinja2 import Environment, FileSystemLoader, StrictUndefined

env = Environment(loader=FileSystemLoader("office-worker/skills/make-pdf/templates"), undefined=StrictUndefined, autoescape=False)
tpl = env.get_template("report.html")

full = {
    "title": "营销分析报告",
    "subtitle": "2026-12-14",
    "kicker": "分析",
    "summary": "一句话导语",
    "sections": [
        {"heading": "结论", "paragraphs": ["第一段"], "bullets": ["要点一"],
         "table": {"headers": ["指标", "值"], "rows": [["A", "1"]]}},
    ],
}
out = tpl.render(**full)
assert "营销分析报告" in out
assert "第 " in out and "页" in out
assert "PingFang SC" in out

empty = tpl.render()          # 所有字段都必须有默认值
script = tpl.render(title="<script>alert(1)</script>")
assert "&lt;script&gt;" in script and "<script>" not in script
print("结果: 通过")
PY
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-template.sh`
Expected: FAIL（模板不存在，`TemplateNotFound`）。

- [ ] **Step 3: 写 `report.html`**

结构要求：

- 顶部 `<meta charset="utf-8">`；`<style>` 放在模板正文里（覆盖 `_BASE_CSS` / `PREMIUM_CSS`）。
- `body { font-family: "PingFang SC", "Hiragino Sans GB", "Noto Sans CJK SC", "Source Han Sans SC", sans-serif; }`。
- 覆盖页脚：
  ```css
  @page { @bottom-center { content: "第 " counter(page) " 页 / 共 " counter(pages) " 页"; } }
  ```
- 所有顶层字段写成 `{{ title|default("") }}`、`{% for s in sections|default([]) %}`；循环内用 `s.heading|default("")`、`s.paragraphs|default([])`、`s.bullets|default([])`；表格用 `{% set t = s.table|default({}) %}`，再取 `t.headers|default([])`、`t.rows|default([])`。
- 所有用户文本加 `|e`（标题、副标题、kicker、summary、heading、段落、要点、表头与单元格）。
- 版式：标题、可选 kicker、副标题、导语、章节（标题 + 段落 + 要点 + 表格）。
- 不引用任何未在 `data_json` 契约中的变量。

- [ ] **Step 4: 写 `SKILL.md`**

Frontmatter：

```yaml
---
name: make-pdf
description: 当用户要求生成 PDF（正式报告、可打印文档、对外发送的版本）时使用；选择仓库内置模板，填充数据后调用 render_document。
---
```

正文必须覆盖：

1. 模板路径：`<Skill BaseDirectory>/templates/report.html`，必须确认路径存在（不存在的路径会被当内联 HTML，渲染出"路径文字"）。
2. `data_json` 契约（Spec 1.9.3 的 JSON 示例）。
3. 调用示例：`template_html` 绝对路径、`out_path` 只传文件名、`data_json` 是 JSON 字符串、`theme` 为 `corporate-blue`、`design_mode` 默认 `standard`。
4. 失败分支：含 `weasyprint` 的错误说明 PDF 引擎不可用；JSON 结构错误最多重试一次。
5. 回复格式同 agent.md。

- [ ] **Step 5: 扩展资产校验**

把 `expected_skills` 改成 `(make-word make-excel make-pdf)`，并追加：

```bash
grep -q 'render_document' office-worker/skills/make-pdf/SKILL.md
grep -q 'template_html' office-worker/skills/make-pdf/SKILL.md
grep -q 'BaseDirectory' office-worker/skills/make-pdf/SKILL.md
[[ -f office-worker/skills/make-pdf/templates/report.html ]]
grep -q '|default(' office-worker/skills/make-pdf/templates/report.html
grep -q '|e' office-worker/skills/make-pdf/templates/report.html
grep -q 'PingFang SC' office-worker/skills/make-pdf/templates/report.html
grep -q 'counter(pages)' office-worker/skills/make-pdf/templates/report.html
```

- [ ] **Step 6: 运行模板与资产测试**

Run: `bash tests/office-worker-template.sh`
Expected: `结果: 通过`。

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`。

- [ ] **Step 7: 用真实渲染器出一份 PDF**

```bash
~/.groot/venvs/office-worker/bin/python - <<'PY'
from office_worker.core.templates import render_pdf
p = render_pdf("office-worker/skills/make-pdf/templates/report.html", "/tmp/owi-template-check.pdf",
               data={"title": "模板自检", "sections": [{"heading": "结论", "paragraphs": ["中文正常"]}]},
               theme="corporate-blue")
print(p)
PY
ls -l /tmp/owi-template-check.pdf
```

预期：打印路径，文件存在且大于 1 KB。

- [ ] **Step 8: 停止点**

不提交。

---

### Task 7: 使用手册 `README.md`

**Files:**
- Create: `office-worker/README.md`
- Modify: `tests/office-worker-assets.sh`

**Interfaces:**
- Consumes: 前面所有资产与变量。
- Produces: 部署者照着能装好、验证、排错的手册；不含任何真实密钥。

- [ ] **Step 1: 扩展校验脚本（预期失败）**

```bash
[[ -f office-worker/README.md ]]
grep -q 'OWI_BIN' office-worker/README.md
grep -q 'DOC_OUTPUT_DIR' office-worker/README.md
grep -q 'DOC_LINK_TEMPLATE' office-worker/README.md
grep -q 'file-download' office-worker/README.md
grep -q 'owi doctor' office-worker/README.md
grep -q '不自动清理' office-worker/README.md
# 手册不含真实密钥（形如 JWT 或 sk- 前缀）
! grep -qE 'eyJ[A-Za-z0-9_-]{10,}|sk-[A-Za-z0-9]{10,}' office-worker/README.md
```

- [ ] **Step 2: 运行确认失败**

Run: `bash tests/office-worker-assets.sh`
Expected: FAIL（README 不存在）。

- [ ] **Step 3: 写 README**

按 `weather/README.md` 的结构写，必须包含：

1. 这是什么 / 适合什么问题 / 不做什么。
2. 前置依赖：Groot、`office-worker-mcp` venv、`file-download` 插件（磁盘模式）、模型能力要求。
3. 包含的资产清单（agent.md、3 个 Skill、模板、MCP）。
4. 配置：`OWI_BIN`、`DOC_OUTPUT_DIR`、`DOC_LINK_TEMPLATE` 的含义与获取方式（**只写变量名，不写值**）。
5. 安装：venv 创建与 `pip install "office-worker-mcp[pdf]"`、`owi doctor`。
6. 部署：`scripts/deploy.sh office-worker --dry-run` → `scripts/deploy.sh office-worker` → 重启 Groot。
7. 验证：`/web/tools` 期望 3 个工具、`tests/smoke.sh office-worker`、三条真实对话与链接验证。
8. 排错：WeasyPrint 缺失、`fuera del directorio permitido`、日期未提供、文件名冲突、插件 404。
9. 运维：**v1 不自动清理**；删除由部署方手工执行。
10. 安全：凭证只在 `gagents.yaml`；手册用 `<your-xxx>` 占位。

- [ ] **Step 4: 运行校验**

Run: `bash tests/office-worker-assets.sh`
Expected: `结果: 通过`。

- [ ] **Step 5: 停止点**

不提交。

---

### Task 8: 部署、冒烟与真实对话验证

**Files:**
- Modify: `docs/reference/environment.md`（变更记录）
- 不新增资产文件。

**Interfaces:**
- Consumes: 全部前面的产物。
- Produces: 可运行的 `office-worker`；验证记录。

- [ ] **Step 1: 静态与脚本校验**

```bash
find office-worker -name '*.json' -print0 | xargs -0 -n1 jq empty
bash tests/deploy-render.sh
bash tests/office-worker-assets.sh
bash tests/office-worker-template.sh
scripts/deploy.sh office-worker --dry-run
```

预期：三个测试都打印"结果: 通过"；dry-run 输出不含 `office-worker/README.md`。

- [ ] **Step 2: 部署并检查渲染结果**

```bash
scripts/deploy.sh office-worker
grep -rn '__[A-Z][A-Z0-9_]*__' ~/.groot/agents/office-worker/ || echo "无未渲染占位符"
```

预期：`已部署 Agent: office-worker`；无未渲染占位符；`~/.groot/agents/office-worker/` 下没有 README.md。

- [ ] **Step 3: 重启 Groot（需要用户确认）**

`agent.md` 与 `mcp/` 不热加载。向用户确认后重启；重启后：

```bash
curl -s "${GROOT_URL:-http://localhost:8080}/web/health" | jq '.checks.plugins'
```

预期：插件进程正常（`file-download` 若已部署，也应无 `error`）。

- [ ] **Step 4: 核对工具清单（需要 Web 会话 Cookie）**

```bash
curl -s "${GROOT_URL:-http://localhost:8080}/web/tools" \
  -H "Cookie: ${GROOT_SESSION}" -H "X-Agent-Name: office-worker" | jq
```

预期：`office-worker` 分组下恰好 3 个工具：`create_word`、`create_excel`、`render_document`；无 `error`。

- [ ] **Step 5: 冒烟**

```bash
GROOT_API_KEY=<key> tests/smoke.sh office-worker
```

预期：API 层 `/models` 正常、`/chat/completions` 返回非空内容。

- [ ] **Step 6: 三条真实对话**

按顺序执行，逐条检查：

1. **Word**：`把下面内容生成 Word：<三段文字>`。预期回复里文件名是可点链接；`~/.groot/output/<文件名>` 存在；`ls -l` 的大小等于工具返回的 `bytes`。
2. **Excel**：`把下面表格生成 Excel：A,B\n1,2`。预期 `.xlsx` 存在；用 `~/.groot/venvs/office-worker/bin/python` + openpyxl 打开，断言表头与两个单元格正确。
3. **PDF**：`把下面内容生成 PDF 报告：<内容>`。预期 `.pdf` 存在；用 PyMuPDF 读取页数 ≥1、首页文本包含标题、页脚包含"第 1 页"。

```bash
~/.groot/venvs/office-worker/bin/python - <<'PY'
import glob, os, fitz
p = sorted(glob.glob(os.path.expanduser("~/.groot/output/*.pdf")))[-1]
doc = fitz.open(p)
print("pages:", len(doc), "text:", doc[0].get_text()[:80])
PY
```

- [ ] **Step 7: 下载链路验证（插件已部署时）**

从回复里取链接，或用文件名直接调：

```bash
curl -sS -D- -o /tmp/dl-check.docx \
  -H "Authorization: Bearer ${GROOT_API_KEY}" \
  "${GROOT_URL:-http://localhost:8080}/plugins/file-download?file=<文件名>"
```

预期：`200`，`Content-Disposition` 里的文件名正确，落盘文件大小与源文件一致。

- [ ] **Step 8: 失败用例**

- 内容为空：`帮我生成 PDF` → Agent 先追问内容，不生成文件。
- 要求 PPTX：`把这些内容做成 PPT` → 明确说明不支持，给出 Word/PDF 替代。
- 日期缺失：只发内容、不给日期 → Agent 询问日期，不猜。

- [ ] **Step 9: 记录**

把命令、时间、结果、跳过的层写入 `docs/reference/environment.md` 的「变更记录」。未执行或失败的步骤如实写明，不写"应该可以"。

- [ ] **Step 10: 停止点**

不提交；等用户明确要求后再 commit。

---

## Self-Review

- **Spec coverage**：1.4 资产清单 → Task 2–7；1.6 工具集 → Task 2；1.7 固定约定 → Task 3；1.8 流程 → Task 3；1.9 格式规格 → Task 4–6；1.10 回复格式 → Task 3；1.11 失败处理 → Task 3–6；1.12 部署与配置 → Task 1、2、8；1.13 验证 → Task 8；1.14 安全 → Task 3、7、8。
- **Type consistency**：`out_path`、`blocks_json`、`sheets_json`、`data_json`、`template_html`、`DOC_LINK_TEMPLATE`、`{file}` 在各任务中同名同义。
- **Review Focus 覆盖**：`out_path` 规则 → assets 脚本；空数据/转义 → 模板测试；Excel 限制 → assets 脚本；文件名规则 → assets 脚本。
- **比例**：计划只给接口、结构与校验，正文内容以 Spec 为准，未逐字转写提示词。

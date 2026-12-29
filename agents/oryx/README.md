# oryx — 入口型协作助手使用手册

把这份 Agent 从仓库部署到本机 Groot，读这一份文件就够了：要准备什么、要配哪些变量、怎么部署、怎么确认装好了。

## 1. 这是什么 / 什么时候用

`oryx` 是入口型协作助手：先判断用户意图，能直接回答就直接回答；需要方案共创、教学或压力测试时加载
对应 Skill；需要联网调研、查天气或生成 Office 文档时委派给 `researcher`、`office-worker`。
用户不需要说出技能名或特定关键词，oryx 会根据问题背后的意图（探索方案 / 想学会 / 已有计划想找漏洞）
自动选择。回答语言始终跟随用户提问的主要语言。委派给 `researcher` 等 Agent 时，oryx 会忠实传递用户
原问题和原始关键词，不改写或猜测版本号/专有名词。

适合交给它的问题：

- “帮我想想这个功能该怎么设计，有哪些方案？”（触发 `brainstorming`）
- “教教我 Event Loop 是怎么回事，我基础一般。”（触发 `teach`）
- “grill me：帮我挑挑这个上线计划的毛病。”（触发 `grill-me`）
- “北京明天天气怎么样？”（委派 `researcher`）
- “把这份调研整理成 Word。”（委派 `office-worker`）

不属于它的范围：它不内置任何 MCP，不直接联天气、不直接抓网页、不直接生成文件；缺少对应 Agent 或
其依赖时，它会说明无法完成并给出替代建议。

## 2. 前置依赖

| 依赖 | 要求 | 获取方式 |
|------|------|----------|
| Groot | 本地实例可启动、`/web/health` 可访问；`/chat/completions` 路径不带 `/v1` | <https://github.com/zfd81/groot.git> |
| 委派的 Agent | 需要调研/天气/文档能力时，本机 Groot 中需已部署 `researcher`、`office-worker` | 本工作区 `agents/researcher`、`agents/office-worker`，分别部署 |
| MCP 可执行文件 / 服务 | 无 | — |
| 外部账号 / 密钥 | oryx 自身只需要 Groot API Key；委派对象的密钥按各 Agent 手册准备 | Groot Web 界面「设置 → API Keys」创建 Groot API Key；其它见对应 Agent 的 `README.md` |
| 模型 | 支持工具调用的对话模型（`agent.md` 未指定 `model` 时用平台默认） | Groot Web 界面配置 |
| Python 插件 | 无 | — |
| 网络 | 本机可访问 `$GROOT_URL` | 本地回环地址即可 |

## 3. 包含的资产

| 类型 | 名称 | 说明 |
|------|------|------|
| Agent 定义 | `agent.md` | 角色、语言规则、可用 Skills、意图判断、工作方式与输出要求 |
| Skill | `brainstorming` | 方案共创与设计讨论；改编自 [obra/superpowers](https://github.com/obra/superpowers) 的 `skills/brainstorming`，附带 `builder-check-prompt.md`、`visual-companion.md`、`scripts/`（上游原文件，仅在环境提供 shell/浏览器时使用） |
| Skill | `teach` | 循序渐进教学；改编自 [mattpocock/skills](https://github.com/mattpocock/skills) 的 `skills/productivity/teach`，附带 `MISSION-FORMAT.md`、`RESOURCES-FORMAT.md`、`LEARNING-RECORD-FORMAT.md` |
| Skill | `grill-me` | 设计树追问压力测试；改编自 [mattpocock/skills](https://github.com/mattpocock/skills) 的 `skills/productivity/grill-me` 与 `grilling`（已合并为单个 Skill） |
| MCP | 无 | oryx 不配置 MCP |
| API 定义 | 无 | 不依赖 api-proxy 或 API 定义 |

三个 Skill 均为手写/上游改编资产，不含自动生成物。Groot 适配说明：

- 去掉了上游的 `disable-model-invocation` 等非 Groot 字段，重写 `description` 触发场景，让模型可按意图自动选用。
- `brainstorming` 在无 `writing-plans`/git/浏览器工具时改为对话内输出设计文档用文字草图；不调用不存在的 Skill。
- `teach` 在无文件工具时在对话中维护 Mission/Resources/Learning Records，课程以 Markdown 输出；查资料委派 `researcher`，需要文件时委派 `office-worker`。
- `grill-me` 已合并上游 `grilling` 全文；事实查证可委派 `researcher`。

## 4. 配置

所有配置写在工作区根唯一的本机文件 `.groot-dev.yaml` 里（扁平 YAML，`KEY: value`，已 git 忽略，不要提交）。工作区未初始化时，在工作区根目录运行 `bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""`，生成 `.groot-dev.yaml` 与 `./gd`；在工作区根执行 `eval "$(./gd env)"` 后变量在当前 shell 可用。

| 变量 | 含义 | 怎么获取 | 必填 |
|------|------|----------|------|
| `GROOT_HOME` | 本机 Groot 工作目录 | 你的 Groot 实例 home，如 `~/.groot` | 是 |
| `GROOT_URL` | 本机 Groot 访问地址 | 如 `http://localhost:8080` | 是 |
| `GROOT_API_KEY` | 调 `/chat/completions`、`/models` 的 Key | Groot Web 界面「设置 → API Keys」创建 | 是 |
| `GROOT_SESSION` | 浏览器 `/ui/` 登录后的 Web 会话 Cookie，供 `./gd agent smoke` Web 层核对 `/web/tools`、`/web/skills` | 登录后从浏览器复制；环境变量 `GROOT_SESSION=<cookie>` 优先，也可写本机 `.groot-dev.yaml`；不要写进仓库文件或 Agent 资产 | 否（不设则 Web 层跳过） |

`oryx` 的 `agent.md`、`skills/` 中没有任何需要部署时渲染的占位符，不需要为本 Agent 追加其他变量。

> **凭证只填本机 `.groot-dev.yaml`，不要写进仓库任何文件、日志或对话记录。** 本文档只出现变量名与 `<your-groot-api-key>` 占位符。

## 5. 部署步骤

在工作区根目录执行，按顺序：

```bash
# 1) 准备本机配置 .groot-dev.yaml（首次使用先初始化工作区）：
#    在工作区根目录运行 bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""
#    或参考技能目录 templates/config.example.yaml 手工创建 .groot-dev.yaml 并按第 4 节补变量（不写真实值）
#    .groot-dev.yaml 含 GROOT_HOME / GROOT_URL / GROOT_API_KEY 三项（API Key 在 Groot Web 界面「设置 → API Keys」创建）
#    oryx 不需要额外变量；该文件已 git 忽略，不要把真实值写进仓库、日志或手册
eval "$(./gd env)"                  # 载入 GROOT_HOME / GROOT_URL / GROOT_API_KEY 到当前 shell

# 2) 静态校验（无凭证，先拦住格式/占位符/手册问题）
./gd agent check oryx

# 3) 部署预演：确认占位符都能渲染、同步清单符合预期
./gd agent deploy --dry-run oryx

# 4) 正式部署
./gd agent deploy oryx
```

每一步的预期结果：

- 第 2 步输出 `[PASS]` 行与 `结果: 通过`，无 `[FAIL]`。
- 第 3 步不写文件；输出 `[dry-run] 将部署 Agent: oryx -> ...` 与 rsync 预览清单，`README.md` 不在清单里。
- 第 4 步输出 `已部署 Agent: oryx -> ...`，并打印生效方式提示。
- 部署目标只有 `agent.md`、`mcp/`、`skills/` 等资产；本手册 `agents/oryx/README.md` 是仓库侧文档，不随部署发布。

### 重启 Groot（部署后必须执行）

`agent.md` 只在 Groot 启动时读取，首次部署或修改 `agent.md` 后需要重启；`skills/` 下一次请求即生效。本技能的脚本不会自动重启 Groot。重启前先确认没有正在进行的会话，任选一种方式：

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

部署后若需重新确认：`eval "$(./gd env)"` 后查看 `$GROOT_URL/web/health`，再按第 6 节做冒烟与真实对话。

## 6. 验证

在工作区根执行；使用 `$GROOT_URL` / `$GROOT_API_KEY` 前先在当前 shell 执行 `eval "$(./gd env)"` 载入变量。

**① 静态校验（无凭证）**

```bash
./gd agent check oryx
```

成功：`[PASS]` 行与 `结果: 通过`。

**② 健康检查（免认证）**

```bash
eval "$(./gd env)"
curl -s "$GROOT_URL/web/health" | jq '.checks.mcp_servers'
```

成功：`status` 为 `healthy`；oryx 自身没有 MCP，因此不要求新增 MCP 条目。`.checks.mcp_servers` 报告的是默认 `groot` Agent 的 MCP，只反映 Groot 与其它 MCP，不能证明本 Agent 已加载；本 Agent 的加载与对话验证以第 ③/④ 步为准（带 Web Cookie 时也可查看 `/web/agents`：`./gd env` 不导出 `GROOT_SESSION`，需先 `eval "$(./gd env)"` 再 `export GROOT_SESSION="<你的 Web 会话 Cookie>"`，然后执行 `curl -s "$GROOT_URL/web/agents" -H "Cookie: $GROOT_SESSION"`）。

**③ 冒烟（API 层需要 `GROOT_API_KEY`，Web 层需要 `GROOT_SESSION`）**

```bash
./gd agent smoke oryx
```

- 健康层免认证；API 层调用 `GET /models` 与 `POST /chat/completions`（`agent_name=oryx`）；Web 层用 `GROOT_SESSION` 核对 `GET /web/tools`、`GET /web/skills`（`X-Agent-Name: oryx`）。
- 缺凭证时对应层打印「跳过」，实际输出 `结果: 部分通过（跳过 N 层：<层名列表>；跳过不等于通过）` 并退出 0；跳过不等于通过，补上凭证再跑，全部层执行且通过才是 `结果: 通过`，任一层失败输出 `结果: 失败` 并退出 1。
- 设置 Web 层凭证：从浏览器 `/ui/` 登录后复制 Web 会话 Cookie，用环境变量 `GROOT_SESSION=<cookie>` 或写入本机 `.groot-dev.yaml`（不要写进仓库文件或 Agent 资产）后重跑：

```bash
GROOT_SESSION="<你的 Web 会话 Cookie>" ./gd agent smoke oryx
```

**④ 一次真实对话（请求路径不带 `/v1`）**

```bash
eval "$(./gd env)"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"user":"manual-verify","agent_name":"oryx","messages":[{"role":"user","content":"帮我用中文简单介绍一下 HTTP 404 是什么意思"}]}' | jq -r '.choices[0].message.content'
```

预期：HTTP 200，`choices[0].message.content` 直接用中文回答 404 的含义，不加载 Skill、不委派，也不出现过程旁白；响应还带 `session_id` 与 `id` 字段。

实际回复样例（脱敏节选）：

```text
HTTP 404 是一个 HTTP 状态码，意思是**服务器找不到你要的资源**。

- **谁返回的**：服务器（或它前面的网关）返回给你，不是网络断了。
- **含义**：服务器正常运行、能接收请求，但请求的那个 URL 对应的页面/文件/接口在它这里不存在。
```

模型生成内容可能措辞不同，但必须直接给出 404 含义，不加载 Skill、不委派。

再测语言跟随与委派（示例）：

```bash
eval "$(./gd env)"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"user":"manual-verify","agent_name":"oryx","messages":[{"role":"user","content":"What is the weather in Beijing tomorrow?"}]}' | jq -r '.choices[0].message.content'
```

预期：委派 `researcher`（天气查询经其 `weather-query` Skill 完成）后用英文回答；委派对象未部署时会如实说明无法查询。

## 7. 生效方式与常见故障

| 改动 | 生效方式 |
|------|----------|
| `agent.md`（含 `description`、`agents`） | 部署后重启 Groot 才生效 |
| `mcp/*.json` | 部署后重启 Groot 才生效（oryx 当前无 MCP） |
| `skills/*/SKILL.md` 及辅助文件 | 部署后下一次请求即生效，无需重启（Groot 每次请求实时扫描） |
| `README.md` 更新手册 | 仅仓库文档，不部署，不影响运行 |

常见故障：

| 现象 | 原因 | 处理 |
|------|------|------|
| 部署报 `未定义的配置变量:` 或 `配置变量为空:` | `.groot-dev.yaml` 没填该变量或值为空 | 按第 4 节补齐后重新 `./gd agent deploy oryx` |
| `/web/health` 的 MCP `tools_count: 0` 且带 `error` | 此为 Groot 其它 MCP 的故障，与 oryx 无关（oryx 无 MCP） | 按报错修正对应 MCP 的路径/变量后重启 Groot |
| 调用返回 401 | `GROOT_API_KEY` 缺失或无效，或请求路径写成了 `/v1/chat/completions` | 在 Groot Web 界面重新创建 Key，更新 `.groot-dev.yaml` 的 `GROOT_API_KEY`，确认请求头 `Authorization: Bearer <your-groot-api-key>` 且路径不带 `/v1` |
| 回答没有按预期选用 Skill | `agent.md` 尚未重启生效，或 Skill 的 `description` 未被模型识别，或 Skill 未部署 | 重启 Groot 后重试；确认已 `./gd agent deploy oryx`；用 `/web/skills`（请求头 `X-Agent-Name: oryx`）核对 `brainstorming`、`teach`、`grill-me` 是否在清单中 |
| 问天气/调研/生成文档时回答做不到 | 对应 `researcher`、`office-worker` 未部署或自身依赖未配置 | 分别部署并按其 `README.md` 验证；oryx 只负责委派 |
| 改了 `agent.md` 但行为没变 | `agent.md` 只在启动时读取，未重启 Groot | 重启 Groot 后再试；`skills/` 改动下一次请求即生效 |
| 未重启 Groot 时仍看不到 oryx | 新 Agent 目录需要重启后才加载 | 按第 5 节重启 Groot，再查看 `/web/agents` |

## 8. Skills 来源、当前版本与升级

三个技能是上游技能文件的 Groot 适配版，来源与当前锁定版本：

| Skill | 上游仓库与路径 | 锁定版本（commit） |
|-------|----------------|--------------------|
| `brainstorming` | `obra/superpowers` 的 `skills/brainstorming` | `522986dabe61` |
| `teach` | `mattpocock/skills` 的 `skills/productivity/teach` | `688f28b1fffc` |
| `grill-me` | `mattpocock/skills` 的 `skills/productivity/grill-me` + `grilling` | `688f28b1fffc` |

上游的文件除三个 `SKILL.md` 外均原样保留（`scripts/`、`*-FORMAT.md`、`builder-check-prompt.md`、
`visual-companion.md`）；`agents/openai.yaml` 未复制，因为 Groot 不读取该元数据。
每个 `SKILL.md` 顶部有来源与锁定 commit 注释。适配改动只涉及：

- frontmatter：只保留 `name` / `description`，重写 description 写清触发场景；删除
  `disable-model-invocation` 与 `argument-hint`，允许按意图自动选用。
- 顶部新增 `Groot 运行环境与语言` 块：跟随用户语言、无文件/shell/浏览器工具时的降级方式、委派
  `researcher` / `office-worker` 的方式。
- `brainstorming`：`writing-plans` 调用改为“存在则调用，否则对话内给出计划”；Visual Companion
  只在提供 shell/浏览器工具时使用；工具缺失时设计文档在对话中输出。
- `teach`：文件工作区改为“有文件工具用文件、默认在对话中维护同等状态”；课程默认 Markdown，
  需要文件时委派 `office-worker`，查资料委派 `researcher`。
- `grill-me`：合并上游 `grill-me` 与 `grilling` 全文；事实查证由“派生子代理”改为“使用可用工具
  或委派 `researcher`”。

升级步骤：

```bash
# 1) 拉取上游最新版本到临时目录并查看与当前适配版的 diff（只读，不改仓库）
bash docs/superpowers/scripts/oryx-skills-upstream.sh

# 2) 按 diff 人工合并：未改动的辅助文件可直接覆盖；SKILL.md 保留顶部来源注释与
#    “Groot 运行环境与语言”块，将上游正文的更新合并进来，并重新应用上面的适配改动。

# 3) 更新本节的锁定 commit 与各 SKILL.md 顶部注释中的 commit。

# 4) 校验并部署（Skills 下一次请求即生效，无需重启 Groot）
./gd agent check oryx && ./gd agent deploy oryx
```

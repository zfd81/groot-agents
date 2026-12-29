# researcher — 联网查询助手 使用手册

把这份 Agent 从仓库部署到本机 Groot，读这一份文件就够了：要准备什么、要配哪些变量、怎么部署、怎么确认装好了。

## 1. 这是什么 / 什么时候用

`researcher` 是联网查询助手，负责两类依赖互联网 API 的查询：

- **天气查询**：查任意地点的当前实况与未来 1–3 天预报，中文回答并标注地点与当地观测时间。
- **联网调研**：围绕一个问题搜索公开网页、抓取正文，输出带编号来源的中文报告；每条事实都能追溯到具体页面。

两者都用实际接口返回的数据作答，不用模型记忆补答。

适合交给它的问题：

- "北京现在天气怎么样，冷不冷？"
- "明天上海要带伞吗？"
- "朝阳区的天气"（区县名，会先消歧再回答）
- "对比 A 与 B 两个库在设计上的差异，给出处"
- "某框架的官方文档里，TLS 应该怎么配置？"

不属于它的范围：

- 天气：超过 3 天的预报、历史天气、空气质量、天气预警、海洋与天文数据。
- 调研：抓取需要登录的页面、PDF / 图片 / Office 文档解析、站内爬取、批量数据采集。

问这些它会说明做不到。

## 2. 前置依赖

| 依赖 | 要求 | 获取方式 |
|------|------|----------|
| Groot | 能正常启动、`/web/health` 可访问；`/chat/completions` 路径不带 `/v1` | <https://github.com/zfd81/groot.git>；安装与启动见其 README |
| limbs | 可执行文件绝对路径，提供 `api-proxy` 与 `web-fetch` 两个子命令 | <https://gitee.com/moss81/limbs.git>，`make build` 产出 `dist/limbs` |
| web-search 插件 | Groot 侧提供接口 `/plugins/web-search` | 插件不在本工作区维护，装法与接口约定见插件自己的 README；未装或未启动时搜索返回 503 |
| WeatherAPI 账号 | 一个可用的 Key（免费套餐即可，`days` 上限 3） | <https://www.weatherapi.com/> 注册，在控制台查看 Key |
| 模型 | 支持工具调用的对话模型 | 本 Agent 的 `agent.md` 未指定 `model`，使用 Groot 平台默认模型 |
| Python 插件 | Groot 侧 `web-search` 插件（调研路径需要，见上） | 插件自己的 README |
| 网络 | Groot 进程能访问外部网页与 `https://api.weatherapi.com` | `web-fetch` 默认拦截内网地址，调研公开站点无需额外参数；内网代理环境需放行 WeatherAPI 域名 |

天气接口不需要 `web-fetch`；调研需要。

## 3. 包含的资产

| 类型 | 名称 | 说明 |
|------|------|------|
| Agent 定义 | `agent.md` | 角色、可用工具、工作方式、输出要求与约束 |
| Skill | `web-research` | 用户要求调研、了解、对比某个主题或联网查资料并要来源时使用；手写编排：提炼 1 组关键词 → 搜索 1 次 → 一次批量抓取该次全部有效 URL → 整理 → 输出，含失败分支 |
| Skill | `web-search` | 由 `web-research` 流程调用；手写 Skill，对应 `agents/researcher/apis/web_search.json`，修改 API 定义时同步更新 |
| Skill | `weather-query` | 用户问某地当前天气、气温、是否下雨或 1–3 天预报时使用；手写编排：解析地点与时间 → 消歧 → 选接口 → 提取字段 → 输出，含失败分支 |
| Skill | `weather-search` | 由 `weather-query` 流程调用；手写 Skill，对应 `agents/researcher/apis/weather_search.json`，修改 API 定义时同步更新 |
| Skill | `weather-current` | 由 `weather-query` 流程调用；手写 Skill，对应 `agents/researcher/apis/weather_current.json`，修改 API 定义时同步更新 |
| Skill | `weather-forecast` | 由 `weather-query` 流程调用；手写 Skill，对应 `agents/researcher/apis/weather_forecast.json`，修改 API 定义时同步更新 |
| MCP | `api-proxy` | `mcp/api-proxy.json`；`command` 为 `LIMBS_BIN` 指向的可执行文件，`args` 为 `api-proxy --api-dir API_DIR`，`env` 含 `GROOT_URL`、`GROOT_API_KEY`、`WEATHERAPI_KEY` |
| MCP | `web-fetch` | `mcp/web-fetch.json`；`command` 同上，`args` 为 `web-fetch --timeout 15 --cache-ttl 300 --page-chars 12000 --many-max-urls 20 --many-concurrency 5 --many-timeout 60` |
| API 定义 | `agents/researcher/apis/` | `agents/researcher/apis/web_search.json`、`agents/researcher/apis/weather_search.json`、`agents/researcher/apis/weather_current.json`、`agents/researcher/apis/weather_forecast.json`；随 `./gd agent deploy researcher` 部署到 `$GROOT_HOME/agents/researcher/apis/`（即 `API_DIR`） |

`api-proxy` 的 `env` 里列出 `GROOT_URL`、`GROOT_API_KEY`、`WEATHERAPI_KEY` 三个变量，原因见第 4 节。

## 4. 配置

所有配置写在工作区根唯一的本机文件 `.groot-dev.yaml` 里（扁平 YAML，`KEY: value`，已 git 忽略，不要提交）。工作区未初始化时，在工作区根目录运行 `bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""`，生成 `.groot-dev.yaml` 与 `./gd`；在工作区根执行 `eval "$(./gd env)"` 后变量在当前 shell 可用。

| 变量 | 含义 | 怎么获取 | 必填 |
|------|------|----------|------|
| `GROOT_HOME` | 本机 Groot 工作目录 | 你的 Groot 实例 home，如 `~/.groot` | 是 |
| `GROOT_URL` | 本机 Groot 访问地址 | 如 `http://localhost:8080` | 是 |
| `GROOT_API_KEY` | 调 `/chat/completions`、`/models` 与 `/plugins/web-search` 的 Key；也注入 api-proxy 进程环境 | Groot Web 界面「设置 → API Keys」创建 | 是 |
| `GROOT_SESSION` | 浏览器 `/ui/` 登录后的 Web 会话 Cookie，供 `./gd agent smoke` Web 层核对 `/web/tools`、`/web/skills` | 登录后从浏览器复制；环境变量 `GROOT_SESSION=<cookie>` 优先，也可写本机 `.groot-dev.yaml`；不要写进仓库文件或 Agent 资产 | 否（不设则 Web 层跳过） |
| `LIMBS_BIN` | limbs 可执行文件的绝对路径 | 从 limbs 仓库 `make build` 构建后取 `dist/limbs` 的绝对路径 | 是 |
| `API_DIR` | api-proxy 读取 API 定义的目录，值为 `$GROOT_HOME/agents/researcher/apis` | 在 `.groot-dev.yaml` 手工填写（指向部署目标内目录）；`./gd agent deploy researcher` 会把 `agents/researcher/apis/` 同步到该目录 | 是 |
| `WEATHERAPI_KEY` | WeatherAPI 的 Key；也注入 api-proxy 进程环境 | <https://www.weatherapi.com/> 注册后获取 | 是 |

**为什么本 Agent 也要 `WEATHERAPI_KEY`**：`API_DIR` 内的 api-proxy 启动时会校验目录里**所有** API 定义引用的凭证变量；只要有一个为空，整个 api-proxy 起不来。该目录同时有 `agents/researcher/apis/weather_*.json` 与 `agents/researcher/apis/web_search.json`，所以 `researcher` 的 MCP 配置同时列出 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`，并在部署时由 `.groot-dev.yaml` 同名变量渲染进 MCP `env`。

`agents/researcher/apis/*.json` 中的 `$${GROOT_URL}`、`$${GROOT_API_KEY}`、`$${WEATHERAPI_KEY}` 是 api-proxy 运行期从进程环境展开的写法；对应值来自上面 MCP `env`，不需要在 Groot 进程环境里另行设置。

> **凭证只填本机 `.groot-dev.yaml`，不要写进仓库任何文件、日志或对话记录。** 本文档中出现的 `<your-groot-api-key>`、`<your-weatherapi-key>` 都只是占位符，不是真实值，也不能被替换后提交。

## 5. 部署步骤

在工作区根目录执行，按顺序：

```bash
# 1) 准备本机配置 .groot-dev.yaml（首次使用先初始化工作区）：
#    在工作区根目录运行 bash <技能目录>/scripts/init.sh --groot-home ~/.groot --url http://localhost:8080 --api-key ""
#    或参考技能目录 templates/config.example.yaml 手工创建 .groot-dev.yaml 并按第 4 节补变量（不写真实值）
#    .groot-dev.yaml 含 GROOT_HOME / GROOT_URL / GROOT_API_KEY 三项（API Key 在 Groot Web 界面「设置 → API Keys」创建）
#    按第 4 节补齐 LIMBS_BIN、API_DIR、WEATHERAPI_KEY；该文件已 git 忽略，不要把真实值写进仓库、日志或手册
eval "$(./gd env)"                  # 载入 GROOT_HOME / GROOT_URL / GROOT_API_KEY 到当前 shell

# 2) 静态校验（无凭证，先拦住格式/占位符/手册问题）
./gd agent check researcher

# 3) 部署预演：确认占位符都能渲染、同步清单符合预期
./gd agent deploy --dry-run researcher

# 4) 正式部署（含 agents/researcher/apis/*.json -> $GROOT_HOME/agents/researcher/apis/）
./gd agent deploy researcher
```

每一步的预期结果：

- 第 2 步输出 `[PASS]` 行与 `结果: 通过`，无 `[FAIL]`。
- 第 3 步不写文件；输出 `[dry-run] 将部署 Agent: researcher -> ...` 与 rsync 预览清单，`README.md` 不在清单里。
- 第 4 步输出 `已部署 Agent: researcher -> ...` 并打印生效方式提示；`agent.md`、`mcp/*.json`、`skills/*/SKILL.md` 中的占位符被渲染，`agents/researcher/apis/*.json` 原样复制到 `$GROOT_HOME/agents/researcher/apis/`。
- 修改 `agents/researcher/apis/*.json` 后，同步更新 `skills/` 下对应手写 Skill（`web-search`、`weather-search`、`weather-current`、`weather-forecast`）的说明与参数。
- `agents/researcher/README.md` 是仓库侧文档，不随部署发布。

### 重启 Groot（部署后必须执行）

`agent.md`、`mcp/` 与 `agents/researcher/apis/` 只在 Groot 启动时读取，部署后需要重启；`skills/` 下一次请求即生效，无需重启。本技能的脚本不会自动重启 Groot。重启前先确认没有正在进行的会话，任选一种方式：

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
./gd agent check researcher
```

成功：`[PASS]` 行与 `结果: 通过`。

**② 健康检查（免认证）**

```bash
eval "$(./gd env)"
curl -s "$GROOT_URL/web/health" | jq '.checks.mcp_servers'
```

成功：`.checks.mcp_servers.status` 为 `healthy`，列出的 MCP 都**没有** `error` 字段。`/web/health` 报告的是默认 `groot` Agent 的 MCP，不列出 `researcher` 的 `api-proxy` 与 `web-fetch`；验证本 Agent 的 MCP 与工具以第 ③ 步冒烟的 API 层为准，带 Web Cookie 时也可用 `GET /web/tools`（请求头 `X-Agent-Name: researcher`）确认能看到 `call_api`、`fetch`、`fetch_many`。

**③ 冒烟（API 层需要 `GROOT_API_KEY`，Web 层需要 `GROOT_SESSION`）**

```bash
./gd agent smoke researcher
```

- 健康层免认证；API 层调用 `GET /models` 与 `POST /chat/completions`（`agent_name=researcher`）；Web 层用 `GROOT_SESSION` 核对 `GET /web/tools`、`GET /web/skills`（`X-Agent-Name: researcher`）。
- 缺凭证时对应层打印「跳过」，实际输出 `结果: 部分通过（跳过 N 层：<层名列表>；跳过不等于通过）` 并退出 0；跳过不等于通过，补上凭证再跑，全部层执行且通过才是 `结果: 通过`，任一层失败输出 `结果: 失败` 并退出 1。
- 设置 Web 层凭证：从浏览器 `/ui/` 登录后复制 Web 会话 Cookie，用环境变量 `GROOT_SESSION=<cookie>` 或写入本机 `.groot-dev.yaml`（不要写进仓库文件或 Agent 资产）后重跑：

```bash
GROOT_SESSION="<你的 Web 会话 Cookie>" ./gd agent smoke researcher
```

**④ 一次真实对话（请求路径不带 `/v1`）**

```bash
eval "$(./gd env)"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"user":"manual-verify","agent_name":"researcher","messages":[{"role":"user","content":"用一句话说明 limbs 是什么，并给出处"}]}' | jq -r '.choices[0].message.content'
```

成功：HTTP 200，`choices[0].message.content` 为中文回答，结论在前，末尾有编号来源清单（形如 `[1] 标题 — URL（站点，日期）`），且至少一条来源是实际抓取过的页面；响应还带 `session_id` 与 `id` 字段。

实际回复样例（脱敏节选）：

```text
## 结论
- 一句话：limbs 是 limb 的复数，核心含义是“肢、肢体”……[1][2][3]

## 来源
[1] 肢 - 维基百科，自由的百科全书 — https://zh.wikipedia.org/zh-hans/%E8%82%A2（维基媒体基金会，2008-06-12）
[2] 必应词典 - limbs — http://cn.bing.com/dict/?view=touch&q=limbs&mkt=zh-CN&setlang=ZH（cn.bing.com）
```

模型生成内容可能措辞不同，但必须保留结论与编号来源结构，且至少引用一条实际抓取过的页面。

**⑤ 一次天气对话**

```bash
eval "$(./gd env)"
curl -sS -X POST "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer $GROOT_API_KEY" \
  -H 'Content-Type: application/json' \
  -d '{"user":"manual-verify","agent_name":"researcher","messages":[{"role":"user","content":"北京现在天气怎么样？"}]}' | jq -r '.choices[0].message.content'
```

成功：第一句是结论（如“北京现在晴，-5°C，体感 -9°C”），随后列出具体数据，地点写成“城市（省份/国家）”，时间用当地时间并注明时区。

## 7. 生效方式与常见故障

| 改动 | 生效方式 |
|------|----------|
| `agent.md`（含 `description`、`agents`） | 部署后重启 Groot 才生效 |
| `mcp/*.json` | 部署后重启 Groot 才生效 |
| `agents/researcher/apis/*.json` | 经 `./gd agent deploy researcher` 同步后，重启 Groot 才生效（api-proxy 启动时读取） |
| `skills/*/SKILL.md` 及辅助文件 | 部署后下一次请求即生效，无需重启（Groot 每次请求实时扫描） |
| `README.md` | 仅仓库文档，不部署，不影响运行 |

常见故障：

| 现象 | 原因 | 处理 |
|------|------|------|
| 部署报 `未定义的配置变量: GROOT_API_KEY` 或 `配置变量为空: GROOT_API_KEY` | `.groot-dev.yaml` 没填 `GROOT_API_KEY` | 在 `.groot-dev.yaml` 填上真实 Key 后重新 `./gd agent deploy researcher` |
| 部署报 `未定义的配置变量: WEATHERAPI_KEY` 或 `配置变量为空: WEATHERAPI_KEY` | `.groot-dev.yaml` 漏填或留空 | 按第 4 节补齐；api-proxy 目录内的四个 API 定义共享凭证，`GROOT_API_KEY` 与 `WEATHERAPI_KEY` 都要提供 |
| `/web/tools`（Web Cookie + `X-Agent-Name: researcher`）里没有 `call_api`，或 Groot 日志报 `fork/exec ... no such file` | `LIMBS_BIN` 路径不对或文件不可执行 | 改成 limbs 可执行文件的绝对路径，`chmod +x` 后重启 |
| `/web/tools` 里 `api-proxy` 的工具缺失或异常，或 Groot 日志报 API 目录/凭证相关错误 | `API_DIR` 不存在、未部署 `agents/researcher/apis/`，或凭证变量为空 | 确认已执行 `./gd agent deploy researcher`（同步 `agents/researcher/apis/*.json` 到 `$GROOT_HOME/agents/researcher/apis/`），`API_DIR` 指向该目录，且 `GROOT_API_KEY` 与 `WEATHERAPI_KEY` 都已填写 |
| `/web/health` 的 MCP `tools_count: 0` 且带 `error` | MCP 的 `command` 渲染路径不可执行，或该 MCP 依赖的配置变量/共享目录/外部组件缺失 | 按 MCP 报错修正路径或补齐变量/环境后重启 Groot |
| 搜索返回 503 | web-search 插件未启动，或 `GROOT_API_KEY` 无效 | 先确认插件在跑，再核对 Key 是否过期 |
| 调用 `/chat/completions` 返回 401 | `GROOT_API_KEY` 缺失或无效，或请求路径写成了 `/v1/chat/completions` | 在 Groot Web 界面重新创建 Key，更新 `.groot-dev.yaml` 的 `GROOT_API_KEY`，确认请求头为 `Authorization: Bearer <your-groot-api-key>` 且路径不带 `/v1` |
| 模型只用搜索摘要作答、不抓正文 | `web-research` Skill 未加载或未部署，或被调用方的 system 消息覆盖 | 确认已执行 `./gd agent deploy researcher`，`skills/web-research/SKILL.md` 的 `name` 与目录一致；带 Web Cookie 时用 `/web/skills`（请求头 `X-Agent-Name: researcher`）核对 Skill 清单 |
| 抓取失败提示 `extraction_failed` | 页面需要 JS 渲染、不是文章页或反爬 | 属预期行为，Agent 会跳过该页并换下一个；换官方文档、仓库 README 这类静态页更稳 |
| `/web/tools` 里 web-fetch 只有 `fetch`、没有 `fetch_many` | limbs 版本过旧，或 Groot 未重启 | 重新构建 limbs 并把 `LIMBS_BIN` 指向新二进制，部署后重启 Groot |
| web-fetch 起不来，日志报 `unknown flag: --many-page-chars` 或 `--many-total-chars` | 配置沿用了旧版 limbs 的 `fetch_many` 参数 | 从 `mcp/web-fetch.json` 删掉这两个参数，改用 `--page-chars` 后重新部署、重启 Groot |
| 报告里多条来源标“内容截断” | 页面正文超过 `--page-chars` 12000 字符，web-fetch 不提供续读 | 属预期行为；需要更完整正文时调大 `--page-chars`（上限 100000），代价是上下文变长 |
| 调研回答来源只有 3~5 条，但搜索返回了更多条目 | `web-research` Skill 没有按批量路径执行 | 核对 Skill 版本；确认部署后重启了 Groot |
| 每次调研搜索了两次 | `agent.md` / `web-research` Skill 还是旧版 | 部署 `researcher` 后重启 Groot（`agent.md` 只在启动时读取）；Skill 实时生效 |
| 回答里说“天气服务凭证无效” | WeatherAPI Key 无效（接口返回 401） | 到 WeatherAPI 控制台核对 Key，改 `.groot-dev.yaml` 的 `WEATHERAPI_KEY` 后重新部署并重启 |
| 地名答错，如问“朝阳区”返回安徽的朝阳 | 消歧步骤没执行 | 明确说省份或给坐标；正常情况下 `weather-query` 会先调 `weather_search` 核对国家/省份 |
| 天气回答不完整，或工具结果带 `truncated: true` | `days` 取大了，响应超过截断阈值 | 改问更短的时间范围；`days` 只取 1–3，问明天用 2、问现在用 `weather_current` |
| 天气接口返回 429 | WeatherAPI 套餐限流 | 稍后再试，不要连续重试 |
| 天气问题走了网页调研，或调研问题调了天气接口 | `agent.md` 路由或 Skill `description` 未生效 | 重启 Groot 后重试；用 `/web/skills`（请求头 `X-Agent-Name: researcher`）核对六个 Skill 是否都在清单中 |
| 改了 `agent.md` 但行为没变 | `agent.md` 只在启动时读取，未重启 Groot | 重启 Groot 后再试；`skills/` 改动下一次请求即生效 |

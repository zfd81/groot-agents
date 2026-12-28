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
- "某个术语是什么意思，最早出自哪篇文档？"
- "帮我查一下某项标准最近有没有更新，列出官方来源"

不属于它的范围：

- 天气：超过 3 天的预报、历史天气、空气质量、天气预警、海洋与天文数据。
- 调研：抓取需要登录的页面、PDF / 图片 / Office 文档解析、站内爬取、批量数据采集。

问这些它会说明做不到。

## 2. 前置依赖

| 依赖 | 要求 | 获取方式 |
|------|------|----------|
| Groot | 能正常启动、`/web/health` 可访问 | <https://gitee.com/moss81/groot.git>；安装与启动见其 README |
| limbs | 可执行文件绝对路径，提供 `api-proxy` 与 `web-fetch` 两个子命令 | <https://gitee.com/moss81/limbs.git>，`make build` 产出 `dist/limbs` |
| web-search 插件 | Groot 侧提供接口 `/plugins/web-search` | 插件不在本工作区维护，装法与接口约定见插件自己的 README；未装或未启动时搜索返回 503 |
| WeatherAPI 账号 | 一个可用的 Key（免费套餐即可，`days` 上限 3） | <https://www.weatherapi.com/> 注册，在控制台查看 Key |
| 模型 | 支持工具调用的对话模型 | 本 Agent 的 `agent.md` 未指定 `model`，使用 Groot 平台默认模型 |
| 网络 | Groot 进程能访问外部网页与 `https://api.weatherapi.com` | `web-fetch` 默认拦截内网地址，调研公开站点无需额外参数；内网代理环境需放行 WeatherAPI 域名 |

不需要 Python 插件。天气接口不需要 `web-fetch`；调研需要。

## 3. 包含的资产

| 类型 | 名称 | 说明 |
|------|------|------|
| Skill | `web-research` | 手写编排（调研）：提炼 1 组关键词 → 搜索 1 次 → 一次批量抓取该次全部有效 URL → 整理 → 输出，含失败分支 |
| Skill | `web-search` | 由 `./ga gen-skills` 从 `apis/web_search.json` 生成，带生成标记，**不要手改** |
| Skill | `weather-query` | 手写编排（天气）：解析地点与时间 → 消歧 → 选接口 → 提取字段 → 输出，含失败分支 |
| Skill | `weather-search` | 由 `./ga gen-skills` 从 `apis/weather_search.json` 生成，带生成标记，**不要手改** |
| Skill | `weather-current` | 由 `./ga gen-skills` 从 `apis/weather_current.json` 生成，带生成标记，**不要手改** |
| Skill | `weather-forecast` | 由 `./ga gen-skills` 从 `apis/weather_forecast.json` 生成，带生成标记，**不要手改** |
| MCP | `api-proxy` | `mcp/api-proxy.json`；`command` 为 `LIMBS_BIN` 指向的可执行文件，`args` 为 `api-proxy --api-dir API_DIR` |
| MCP | `web-fetch` | `mcp/web-fetch.json`；`command` 同上，`args` 为 `web-fetch --timeout 15 --cache-ttl 300 --page-chars 12000 --many-max-urls 20 --many-concurrency 5 --many-timeout 60` |
| 全局 API | `web_search` | `apis/web_search.json`，经 `./ga deploy researcher apis` 部署到 `API_DIR`，不放在本 Agent 目录里 |
| 全局 API | `weather_search`、`weather_current`、`weather_forecast` | 三个 `apis/weather_*.json`，同样经 `./ga deploy researcher apis` 部署到 `API_DIR`，不放在本 Agent 目录里 |

`api-proxy` 的 `env` 里有 `GROOT_API_KEY` 和 `WEATHERAPI_KEY` 两个变量，原因见第 4 节。

## 4. 配置

所有配置写在工作区根唯一的本机文件 `.groot-agent.yaml` 里（已 git 忽略，不要提交；由技能 `init.sh` 生成）。

| 变量 | 含义 | 怎么获取 | 必填 |
|------|------|----------|------|
| `GROOT_HOME` | 本机 Groot 工作目录 | 你的 Groot 实例 home，如 `~/.groot` | 是 |
| `GROOT_URL` | 本机 Groot 访问地址 | 如 `http://localhost:8080` | 是 |
| `GROOT_API_KEY` | 调 `/chat/completions`、`/models` 与 `/plugins/web-search` 的 Key | Groot Web 界面「设置 → API Keys」创建 | 是 |
| `LIMBS_BIN` | limbs 可执行文件的绝对路径 | 从 limbs 仓库 `make build` 构建后取 `dist/limbs` 的绝对路径 | 是 |
| `API_DIR` | api-proxy 读取 API 定义的目录 | 与 Groot 工作目录下的 `api` 目录一致，如 `~/.groot/api` | 是 |
| `WEATHERAPI_KEY` | WeatherAPI 的 Key | <https://www.weatherapi.com/> 注册后获取 | 是（见下） |

**为什么本 Agent 也要 `WEATHERAPI_KEY`**：`API_DIR` 是全局共享目录，api-proxy 启动时会校验目录里**所有** API 定义引用的凭证变量；只要有一个为空，整个 api-proxy 起不来。`apis/weather_*.json` 也在同一目录，所以 `researcher` 的 MCP 配置同样列出了它。

> **凭证只填本机 `.groot-agent.yaml`，不要写进仓库任何文件、日志或对话记录。** 本文档中出现的 `<your-groot-api-key>`、`<your-weatherapi-key>` 都只是占位符，不是真实值，也不能被替换后提交。

## 5. 部署步骤

在工作区根目录执行，按顺序：

```bash
# 1) 准备本机配置 .groot-agent.yaml（工作区未初始化时先运行技能的 init.sh）
#    确认 GROOT_HOME / GROOT_URL / GROOT_API_KEY，并按第 4 节补齐 LIMBS_BIN、API_DIR、WEATHERAPI_KEY
test -f .groot-agent.yaml || bash <技能目录>/scripts/init.sh \
  --groot-home ~/.groot --url http://localhost:8080 --api-key ""

# 2) 静态校验（无凭证）
./ga check researcher

# 3) 修改过 apis/*.json 时重新生成 api-proxy Skill（正常部署可跳过）
./ga gen-skills researcher web_search weather_search weather_current weather_forecast

# 4) 部署预演
./ga deploy --dry-run researcher apis

# 5) 正式部署（Agent 与全局 API 一起落地）
./ga deploy researcher apis
```

预期结果：

- 第 2 步输出 `结果: 通过`，无 `[FAIL]`。
- 第 4 步不写文件；输出 `[dry-run] 将部署 Agent: researcher` 与 `[dry-run] 将同步 apis`，预览清单里不出现 `README.md`。
- 第 5 步先看到 `已同步 apis -> ...`，再看到 `已部署 Agent: researcher`，并打印生效方式提示。
- `researcher/README.md` 是仓库侧文档，不随部署发布。

### 重启 Groot（部署后必须执行）

`agent.md` 与 `mcp/` 只在启动时读取；`skills/` 下一次请求即生效。脚本不会自动重启 Groot。重启前确认没有正在进行的会话，任选一种方式：

```bash
# 方式 A（推荐）：打开 $GROOT_URL/ui/ 登录 Web 界面 → 设置 → 集群管理 → 重启
# 方式 B：命令行重启本机监督模式实例
groot -p 8080 status                    # 查看状态与工作进程 PID
kill -TERM <监督进程 PID>               # 工作进程的父进程即监督进程；等待旧进程退出
# 按平时的启动方式重新启动 Groot，例如：
groot
# 等健康检查恢复
until curl -s "$GROOT_URL/web/health" | jq -e '.status == "healthy"' >/dev/null; do sleep 1; done
curl -s "$GROOT_URL/web/health" | jq '.status'
```

## 6. 验证

**① 静态校验（无凭证）**

```bash
./ga check researcher
```

成功：`结果: 通过`。

**② 健康检查（免认证）**

```bash
eval "$(./ga env)"
curl -s "$GROOT_URL/web/health" | jq '.checks.mcp_servers'
```

成功：`api-proxy` 与 `web-fetch` 两条都**没有** `error` 字段；`api-proxy` 的 `tools_count` ≥ 1，`web-fetch` 的 `tools_count` ≥ 2（`fetch` 与 `fetch_many`）。

**③ 冒烟（需要 API Key；核对工具/Skill 清单需要 Web 登录 Cookie）**

```bash
./ga smoke researcher
# 需要 Web 层时：
GROOT_SESSION="<你的 Web 会话 Cookie>" ./ga smoke researcher
```

成功：`结果: 通过`。缺少 `GROOT_API_KEY` 或 `GROOT_SESSION` 时对应层标注跳过——跳过不等于通过。
Cookie 从浏览器登录 `$GROOT_URL/ui/` 后，在开发者工具 Network 的请求头里复制；只放环境变量，不要写进文件。

**④ 一次真实对话**

```bash
curl -s "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer <your-groot-api-key>" \
  -H "Content-Type: application/json" \
  -d '{"user":"manual-verify","agent_name":"researcher","messages":[{"role":"user","content":"用一句话说明 limbs 是什么，并给出处"}]}' | jq -r '.choices[0].message.content'
```

成功：中文回答，结论在前，末尾有编号来源清单（形如 `[1] 标题 — URL（站点，日期）`），且至少一条来源是实际抓取过的页面。

**⑤ 一次天气对话**

```bash
curl -s "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer <your-groot-api-key>" \
  -H "Content-Type: application/json" \
  -d '{"user":"manual-verify","agent_name":"researcher","messages":[{"role":"user","content":"北京现在天气怎么样？"}]}' | jq -r '.choices[0].message.content'
```

成功：第一句是结论（如“北京现在晴，-5°C，体感 -9°C”），随后列出具体数据，地点写成“城市（省份/国家）”，时间用当地时间并注明时区。

## 7. 生效方式与常见故障

| 改动 | 生效方式 |
|------|----------|
| `agent.md`、`mcp/*.json` | 重启 Groot |
| `apis/*.json` | 重启 Groot（api-proxy 启动时读取） |
| `skills/` | 下一次请求即生效，无需重启 |

常见故障：

| 现象 | 原因 | 处理 |
|------|------|------|
| 部署报 `未定义的配置变量: GROOT_API_KEY` 或 `配置变量为空: GROOT_API_KEY` | `.groot-agent.yaml` 没填 `GROOT_API_KEY` | 在 `.groot-agent.yaml` 填上真实 Key 后重新部署 |
| 部署报 `未定义的配置变量: WEATHERAPI_KEY` 或 `配置变量为空` | `.groot-agent.yaml` 漏填或留空 | 按第 4 节补齐；`researcher` 的 api-proxy 与全局 `API_DIR` 共享凭证，两者都要提供 |
| `/web/health` 里 `api-proxy` 的 `tools_count: 0`，带 `fork/exec ... no such file` | `LIMBS_BIN` 路径不对或文件不可执行 | 改成 limbs 可执行文件的绝对路径，`chmod +x` 后重启 |
| `/web/health` 里 `api-proxy` 的 `tools_count: 0`，带目录/凭证相关错误 | `API_DIR` 不存在或共享目录里有 API 的凭证变量为空 | 确认 `./ga deploy researcher apis` 已执行、`API_DIR` 可读，且 `GROOT_API_KEY` 与 `WEATHERAPI_KEY` 都已填写 |
| 搜索返回 503 | web-search 插件未启动，或 `GROOT_API_KEY` 无效 | 先确认插件在跑，再核对 Key 是否过期 |
| `/chat/completions` 返回 401 | `GROOT_API_KEY` 无效，或请求路径写成了 `/v1/chat/completions` | 重新创建 Key 并更新 `.groot-agent.yaml`；路径不带 `/v1` |
| 模型只用搜索摘要作答、不抓正文 | `web-research` Skill 未加载，或被调用方的 system 消息覆盖 | 用 `/web/skills` 核对 Skill 清单；检查会话里是否传了自定义 system 消息 |
| 抓取失败提示 `extraction_failed` | 页面需要 JS 渲染、不是文章页或反爬 | 属预期行为，Agent 会跳过该页并换下一个；换官方文档、仓库 README 这类静态页更稳 |
| `/web/tools` 里 web-fetch 只有 `fetch`、没有 `fetch_many` | limbs 版本过旧，或 Groot 未重启 | 重新构建 limbs 并把 `LIMBS_BIN` 指向新二进制，部署后重启 Groot |
| web-fetch 起不来，日志报 `unknown flag: --many-page-chars` 或 `--many-total-chars` | 配置沿用了旧版 limbs 的 `fetch_many` 参数 | 从 `mcp/web-fetch.json` 删掉这两个参数，改用 `--page-chars` 后重新部署、重启 Groot |
| 报告里多条来源标“内容截断” | 页面正文超过 `--page-chars` 12000 字符，web-fetch 不提供续读 | 属预期行为；需要更完整正文时调大 `--page-chars`（上限 100000），代价是上下文变长 |
| 调研回答来源只有 3~5 条，但搜索返回了更多条目 | `web-research` Skill 没有按批量路径执行 | 核对 Skill 版本；确认部署后重启了 Groot |
| 每次调研搜索了两次 | `agent.md` / `web-research` Skill 还是旧版 | 部署 `researcher` 后重启 Groot（`agent.md` 只在启动时读取）；Skill 实时生效 |
| 回答里说“天气服务凭证无效” | WeatherAPI Key 无效（接口返回 401） | 到 WeatherAPI 控制台核对 Key，改 `.groot-agent.yaml` 后重启 |
| 地名答错，如问“朝阳区”返回安徽的朝阳 | 消歧步骤没执行 | 明确说省份或给坐标；正常情况下 `weather-query` 会先调 `weather_search` 核对国家/省份 |
| 天气回答不完整，或工具结果带 `truncated: true` | `days` 取大了，响应超过截断阈值 | 改问更短的时间范围；`days` 只取 1–3，问明天用 2、问现在用 `weather_current` |
| 天气接口返回 429 | WeatherAPI 套餐限流 | 稍后再试，不要连续重试 |
| 天气问题走了网页调研，或调研问题调了天气接口 | `agent.md` 路由或 Skill `description` 未生效 | 重启 Groot 后重试；用 `/web/skills`（请求头 `X-Agent-Name: researcher`）核对六个 Skill 是否都在清单中 |

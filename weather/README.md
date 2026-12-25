# weather — 天气查询助手 使用手册

把这份 Agent 从仓库部署到本机 Groot，读这一份文件就够了：要准备什么、要配哪些变量、怎么部署、怎么确认装好了。

## 1. 这是什么 / 什么时候用

`weather` 查询任意地点的当前实况与未来 1–3 天预报，用中文回答并标注数据所在地点与当地观测时间。数据来自 WeatherAPI 的公开接口，经 limbs api-proxy 封装成工具调用，Key 由 MCP 的 `env` 注入，不进入模型上下文。

适合交给它的问题：

- "北京现在天气怎么样，冷不冷？"
- "明天上海要带伞吗？"
- "这周末杭州适合出门吗？"
- "朝阳区的天气"（区县名，会先消歧再回答）

范围限制：只支持 3 天内的预报；问更远的日期它会说明限制。不做历史天气、空气质量、天气预警、海洋与天文数据。

## 2. 前置依赖

| 依赖 | 要求 | 获取方式 |
|------|------|----------|
| Groot | 能正常启动、`/web/health` 可访问 | <https://gitee.com/moss81/groot.git>；安装与启动见其 README |
| limbs | 可执行文件绝对路径，提供 `api-proxy` 子命令 | <https://gitee.com/moss81/limbs.git>，`make build` 产出 `dist/limbs` |
| WeatherAPI 账号 | 一个可用的 Key（免费套餐即可，`days` 上限 3） | <https://www.weatherapi.com/> 注册，在控制台查看 Key |
| 模型 | 支持工具调用的对话模型 | 本 Agent 的 `agent.md` 未指定 `model`，使用 Groot 平台默认模型 |
| 网络 | Groot 进程能访问 `https://api.weatherapi.com` | 内网代理环境需放行该域名 |

不需要 Python 插件，也不需要 web-fetch。

## 3. 包含的资产

| 类型 | 名称 | 说明 |
|------|------|------|
| Skill | `weather-query` | 手写编排：解析地点与时间 → 消歧 → 选接口 → 提取字段 → 输出，含失败分支 |
| Skill | `weather-search` | 由 `./ga gen-skills` 从 `apis/weather_search.json` 生成，**不要手改** |
| Skill | `weather-current` | 由 `./ga gen-skills` 从 `apis/weather_current.json` 生成，**不要手改** |
| Skill | `weather-forecast` | 由 `./ga gen-skills` 从 `apis/weather_forecast.json` 生成，**不要手改** |
| MCP | `api-proxy` | `mcp/api-proxy.json`；`command` 为 `LIMBS_BIN` 指向的可执行文件，`args` 为 `api-proxy --api-dir API_DIR` |
| 全局 API | `weather_search`、`weather_current`、`weather_forecast` | 三个 `apis/weather_*.json`，经 `./ga deploy weather apis` 部署到 `API_DIR`，不放在本 Agent 目录里 |

`api-proxy` 的 `env` 里有 `GROOT_API_KEY` 和 `WEATHERAPI_KEY` 两个变量，原因见第 4 节。

## 4. 配置

所有配置写在工作区根唯一的本机文件 `.groot-agent.yaml` 里（已 git 忽略，不要提交；由技能 `init.sh` 生成）。

| 变量 | 含义 | 怎么获取 | 必填 |
|------|------|----------|------|
| `GROOT_HOME` | 本机 Groot 工作目录 | 你的 Groot 实例 home，如 `~/.groot` | 是 |
| `GROOT_URL` | 本机 Groot 访问地址 | 如 `http://localhost:8080` | 是 |
| `GROOT_API_KEY` | 调 `/chat/completions`、`/models` 的 Key | Groot Web 界面「设置 → API Keys」创建 | 是（见下） |
| `LIMBS_BIN` | limbs 可执行文件的绝对路径 | 从 limbs 仓库 `make build` 构建后取 `dist/limbs` 的绝对路径 | 是 |
| `API_DIR` | api-proxy 读取 API 定义的目录 | 与 Groot 工作目录下的 `api` 目录一致，如 `~/.groot/api` | 是 |
| `WEATHERAPI_KEY` | WeatherAPI 的 Key | <https://www.weatherapi.com/> 注册后获取 | 是 |

**为什么本 Agent 也要 `GROOT_API_KEY`**：`API_DIR` 是全局共享目录，api-proxy 启动时会校验目录里**所有** API 定义引用的凭证变量；`apis/web_search.json` 引用了 `GROOT_API_KEY`，只要它为空，整个 api-proxy 起不来，天气接口也就一起不可用。

> **凭证只填本机 `.groot-agent.yaml`，不要写进仓库任何文件、日志或对话记录。** 本文档中出现的 `<your-weatherapi-key>`、`<your-groot-api-key>` 都只是占位符，不是真实值，也不能被替换后提交。

## 5. 部署步骤

在工作区根目录执行，按顺序：

```bash
# 1) 准备本机配置 .groot-agent.yaml（工作区未初始化时先运行技能的 init.sh）
#    确认 GROOT_HOME / GROOT_URL / GROOT_API_KEY，并按第 4 节补齐 LIMBS_BIN、API_DIR、WEATHERAPI_KEY
test -f .groot-agent.yaml || bash <技能目录>/scripts/init.sh \
  --groot-home ~/.groot --url http://localhost:8080 --api-key ""

# 2) 静态校验（无凭证）
./ga check weather

# 3) 修改过 apis/weather_*.json 时重新生成 api-proxy Skill（正常部署可跳过）
./ga gen-skills weather weather_search weather_current weather_forecast

# 4) 部署预演
./ga deploy --dry-run weather apis

# 5) 正式部署（Agent 与全局 API 一起落地）
./ga deploy weather apis
```

预期结果：

- 第 2 步输出 `结果: 通过`，无 `[FAIL]`。
- 第 4 步不写文件；输出 `[dry-run] 将部署 Agent: weather` 与 `[dry-run] 将同步 apis`，预览清单里不出现 `README.md`。
- 第 5 步先看到 `已同步 apis -> ...`，再看到 `已部署 Agent: weather`，并打印生效方式提示。
- `weather/README.md` 是仓库侧文档，不随部署发布。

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
./ga check weather
```

成功：`结果: 通过`。

**② 健康检查（免认证）**

```bash
eval "$(./ga env)"
curl -s "$GROOT_URL/web/health" | jq '.checks.mcp_servers'
```

成功：`api-proxy` 一条**没有** `error` 字段，`tools_count` ≥ 1。

**③ 冒烟（需要 API Key；核对工具/Skill 清单需要 Web 登录 Cookie）**

```bash
./ga smoke weather
# 需要 Web 层时：
GROOT_SESSION="<你的 Web 会话 Cookie>" ./ga smoke weather
```

成功：`结果: 通过`。缺少 `GROOT_API_KEY` 或 `GROOT_SESSION` 时对应层标注跳过——跳过不等于通过。
Cookie 从浏览器登录 `$GROOT_URL/ui/` 后，在开发者工具 Network 的请求头里复制；只放环境变量，不要写进文件。

**④ 一次真实对话**

```bash
curl -s "$GROOT_URL/chat/completions" \
  -H "Authorization: Bearer <your-groot-api-key>" \
  -H "Content-Type: application/json" \
  -d '{"user":"manual-verify","agent_name":"weather","messages":[{"role":"user","content":"北京现在天气怎么样？"}]}' | jq -r '.choices[0].message.content'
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
| 部署报 `未定义的配置变量: WEATHERAPI_KEY` 或 `配置变量为空` | `.groot-agent.yaml` 漏填或留空 | 按第 4 节补齐；`weather` 与 `researcher` 共享 `API_DIR`，两边都要提供 |
| `/web/health` 里 `api-proxy` 的 `tools_count: 0`，带 `fork/exec ... no such file` | `LIMBS_BIN` 路径不对或文件不可执行 | 改成 limbs 可执行文件的绝对路径，`chmod +x` 后重启 |
| `/web/health` 里 `api-proxy` 的 `tools_count: 0`，带目录/凭证相关错误 | `API_DIR` 不存在或共享目录里有 API 的凭证变量为空 | 确认 `./ga deploy weather apis` 已执行、`API_DIR` 可读，且 `GROOT_API_KEY` 与 `WEATHERAPI_KEY` 都已填写 |
| 回答里说“天气服务凭证无效” | WeatherAPI Key 无效（接口返回 401） | 到 WeatherAPI 控制台核对 Key，改 `.groot-agent.yaml` 后重启 |
| 地名答错，如问“朝阳区”返回安徽的朝阳 | 消歧步骤没执行 | 明确说省份或给坐标；正常情况下 `weather-query` 会先调 `weather_search` 核对国家/省份 |
| 回答不完整，或工具结果带 `truncated: true` | `days` 取大了，响应超过截断阈值 | 改问更短的时间范围；`days` 只取 1–3，问明天用 2、问现在用 `weather_current` |
| 接口返回 429 | WeatherAPI 套餐限流 | 稍后再试，不要连续重试 |
| `/chat/completions` 返回 401 | `GROOT_API_KEY` 无效，或请求路径写成了 `/v1/chat/completions` | 重新创建 Key 并更新 `.groot-agent.yaml`；路径不带 `/v1` |
| Skill 未按预期加载 | `skills/` 下不是一级目录，或 frontmatter `name` 与目录不一致 | 以 `/web/skills` 清单为准，核对后重新部署 |

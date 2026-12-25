# Agent 使用手册规范 实施计划

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 把"每个 Agent 必须配套使用手册"写进项目宪法，让部署脚本不发布手册，并为首批两个 Agent（`researcher`、`weather`）补上可直接照做的使用手册。

**Architecture:** 手册放在 `<agent>/README.md`（仓库侧文档）；`scripts/deploy.sh` 的 rsync 增加锚定排除 `--exclude '/README.md'`，运行目录 `~/.groot/agents/<name>/` 只保留 `agent.md`、`mcp/`、`skills/`；`CLAUDE.md` 在 1.1、三、六、七节补条文；`tests/deploy-render.sh` 增加"手册不随部署"的断言。

**Tech Stack:** Bash（deploy.sh / tests）、rsync、Markdown 文档。

**Spec:** `docs/superpowers/specs/2026-12-14-agent-usage-manual-design.md`

## Global Constraints

- 手册文件名固定 `<agent>/README.md`，与 `agent.md` 同级；不进入 `skills/`、`mcp/`。
- 手册**只写变量名与获取途径**：不得出现任何真实 Key、token、数据库口令，也不得出现值的片段；示例值一律 `<your-weatherapi-key>` 这类尖括号占位，报错示例先脱敏为 `<redacted>`。
- 手册中不写机器绝对路径（`/Users/`、`/Volumes/`），路径用 `gagents.yaml` 变量名或 `~/.groot` 表达。
- 手册中不写 `__UPPER__` 形式的部署占位符（如 `__LIMBS_BIN__`），只写裸变量名 `LIMBS_BIN`、`API_DIR`，避免与渲染语法混淆。
- 部署排除用锚定规则 `--exclude '/README.md'`：只排除 Agent 目录根的手册，`skills/` 下的同名文件不受影响。
- `deploy.sh` 保持"只增量覆盖、不删目标目录多余文件"的既有语义；旧的手册残留只提示，不自动删除。
- 本项目直接在 `master` 工作区开发，**禁止建分支/worktree，禁止自动 commit**；任务结束不提交。
- 涉及重启 Groot 的动作必须先征得用户同意；本次不需要重启。
- 文档语言为中文；口径与 `CLAUDE.md` 现有措辞一致。

## Review Focus

1. 本机 `gagents.yaml` 里有真实 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`，写手册时最容易顺手抄进去 → Task 3/4 明确禁止；Task 5 用 grep 查 `eyJ`、`sk-`、长十六进制串、`key=` 带值。
2. 排除规则若写成 `--exclude 'README.md'`（缺前导 `/`）会连 `skills/*/README.md` 一起排除 → Task 1 用测试断言 `skills/demo-skill/README.md` 仍被部署。
3. 手册里出现 `__LIMBS_BIN__` 这类语法会让读者误以为手册里也要填占位符 → Task 3/4 要求裸变量名；Task 5 grep `__[A-Z][A-Z0-9_]*__`。
4. `deploy.sh` 不删多余文件，早期部署过的 `~/.groot/agents/<name>/README.md` 会残留 → Task 1 在部署输出里提示；Task 5 检查目标目录并请用户确认是否删除。
5. 共享 `API_DIR` 的坑最容易在手册里漏写：api-proxy 启动时校验目录内**所有** API 的 `$${VAR}`，任一为空整个 MCP 起不来 → Task 3/4 必须写明 `researcher` 与 `weather` 都要提供 `WEATHERAPI_KEY` 与 `GROOT_API_KEY`。

---

### Task 1: `deploy.sh` 排除根级 `README.md`

**Files:**
- Modify: `scripts/deploy.sh:88`（`RSYNC` 数组）、`scripts/deploy.sh:198-202`（部署输出提示）
- Test: `tests/deploy-render.sh:28-62`（`setup_case` 与场景 1）

**Interfaces:**
- Consumes: 现有 `tests/deploy-render.sh` 的 `setup_case`（在 `$case_dir/repo/demo/` 下造 Agent）与场景 1 的断言风格。
- Produces: 部署后 `$GROOT_HOME/agents/demo/` 不含根级 `README.md`，但含 `agent.md`、`mcp/`、`skills/`；`$API_DIR` 也不接收 `apis/README.md`。

- [ ] **Step 1: 在测试夹具里放入三份 README**

在 `tests/deploy-render.sh` 的 `setup_case` 中，`printf -- '---\ndescription: demo agent\n---\n\ndemo\n' > "$repo/demo/agent.md"` 之后追加：

```bash
  printf '# demo 使用手册\n' > "$repo/demo/README.md"
  mkdir -p "$repo/demo/skills/demo-skill"
  printf '# skills 下的同名文件\n' > "$repo/demo/skills/demo-skill/README.md"
  printf '# apis 目录说明\n' > "$repo/apis/README.md"
```

- [ ] **Step 2: 在场景 1 加断言**

在场景 1 现有 `grep -q '__GROOT_URL__' ...` 断言之后追加：

```bash
[[ ! -f "$case1/groot/agents/demo/README.md" ]] \
  || { echo "FAIL: README.md 被部署到运行目录" >&2; fail=1; }
[[ -f "$case1/groot/agents/demo/agent.md" ]] \
  || { echo "FAIL: agent.md 未部署" >&2; fail=1; }
[[ -f "$case1/groot/agents/demo/skills/demo-skill/README.md" ]] \
  || { echo "FAIL: skills 下的 README.md 被误排除" >&2; fail=1; }
[[ ! -f "$case1/api/README.md" ]] \
  || { echo "FAIL: apis/README.md 被同步到 API_DIR" >&2; fail=1; }
```

- [ ] **Step 3: 运行测试，确认失败**

Run: `bash tests/deploy-render.sh`
Expected: FAIL，输出 `FAIL: README.md 被部署到运行目录`（`apis/README.md` 也可能同时被同步），退出码 1。

- [ ] **Step 4: 给 rsync 加锚定排除**

把 `scripts/deploy.sh` 第 88 行改成：

```bash
RSYNC=(rsync -a --exclude '.DS_Store' --exclude '.gitkeep' --exclude '/README.md')
```

- [ ] **Step 5: 部署输出加提示**

在 `scripts/deploy.sh` 末尾"生效方式"块里，`echo "  - skills/ 的改动下一次调用即生效"` 之后插入：

```bash
echo "  - Agent 目录下的 README.md 是仓库侧文档，不随部署发布；目标目录若已有旧的 README.md，请人工删除"
```

- [ ] **Step 6: 运行测试，确认通过**

Run: `bash tests/deploy-render.sh`
Expected: `结果: 通过`，退出码 0。

---

### Task 2: 宪法条文与人工核对清单

**Files:**
- Modify: `CLAUDE.md:62`（1.1 加第 8 步）、`CLAUDE.md:117-120`（目录树）、`CLAUDE.md:128` 后（镜像规则）、`CLAUDE.md:137` 后（规则第 7 条）、`CLAUDE.md:236` 后（六、安全约束）、`CLAUDE.md:251` 后（七、加第 6 条）
- Modify: `tests/README.md`（`## 1. 静态校验` 的人工核对清单）

**Interfaces:**
- Consumes: Task 1 的最终部署行为（手册不发布）。
- Produces: 条文可供 Task 3/4 的手册写作与 Task 5 的验收对照。

- [ ] **Step 1: 1.1 增加第 8 步**

在 `CLAUDE.md` 第 62 行 `7. **设计文档先行**：...` 之后插入：

```markdown
8. **写使用手册（`<agent>/README.md`）**：说明别人拿到这个 Agent 后怎么部署、怎么验证、怎么排错——前置依赖（limbs、外部账号与密钥的获取途径、模型、插件）、包含的 skills / MCP / 依赖的 `apis/*.json`、要在 `gagents.yaml` 补的变量（只写变量名与获取途径，**不写值**）、可复制的部署命令、验证步骤与预期结果、生效方式与常见故障。内容是仓库侧文档，不随部署发布。
```

- [ ] **Step 2: 目录树补 `README.md`**

把第 117-120 行替换为：

```
├── <agent-name>/                 # 对应 ~/.groot/agents/<agent-name>
│   ├── agent.md                  # Agent 定义：frontmatter + 系统提示词正文
│   ├── README.md                 # 使用手册：仓库侧文档，部署时排除，不进运行目录
│   ├── mcp/<mcp-name>.json       # 该 Agent 的 MCP 配置，一个 MCP 一个文件
│   └── skills/<skill-name>/SKILL.md
```

- [ ] **Step 3: 镜像规则补一条**

在 `CLAUDE.md` 第 128 行那条"Agent 的资产…"之后插入：

```markdown
- Agent 目录下的 `README.md` 是**仓库侧文档**：`scripts/deploy.sh` 同步时排除根级 `README.md`，`~/.groot/agents/<name>/` 中只有 `agent.md`、`mcp/`、`skills/`；Groot 也不读取它。
```

- [ ] **Step 4: 规则补第 7 条**

在 `CLAUDE.md` 第 137 行 `6. 二进制、构建产物…` 之后插入：

```markdown
7. 每个 Agent 目录必须有 `README.md` 使用手册（写什么见 1.1 第 8 步）；缺手册视为该 Agent 未完成。
```

- [ ] **Step 5: 六、安全约束补一条**

在 `CLAUDE.md` 第 236 行"不在仓库、日志、SKILL.md、系统提示词中写入任何密钥…"之后插入：

```markdown
- 使用手册与其它仓库文档只写凭证的**变量名**与获取途径，不得出现任何真实密钥、令牌或数据库口令，也不得出现值的片段；示例一律用 `<your-xxx-key>` 占位，报错示例先脱敏——Key、token、URL 中的 `key=` 参数用 `<redacted>` 替换。
```

- [ ] **Step 6: 七、补第 6 条**

在 `CLAUDE.md` 第 251 行 `5. **命名一致性**…` 之后插入：

```markdown
6. **手册同步**：新增 Agent，或改动某 Agent 的 skills / MCP / API / 配置变量 / 部署方式时，同步更新 `<agent>/README.md`；手册与实际资产不一致按缺陷处理。手册不含凭证值，也不进入运行目录——`scripts/deploy.sh --dry-run` 的输出中不应出现 `<agent>/README.md`。
```

- [ ] **Step 7: 人工核对清单补一条**

在 `tests/README.md` 的"人工核对："列表末尾（`- [ ] 生成的 SKILL.md 带生成标记，未被手改` 之后）追加：

```markdown
- [ ] 每个带 `agent.md` 的一级目录都有 `README.md` 使用手册；手册只出现变量名与 `<your-xxx-key>` 占位，不含真实 Key/token
```

- [ ] **Step 8: 复核条文**

Run: `grep -n "README.md" CLAUDE.md tests/README.md`
Expected: 1.1 第 8 步、目录树、镜像规则、规则第 7 条、六节、七节第 6 条、tests 清单各有一处命中，措辞与上述一致，无重复条目。

---

### Task 3: `researcher/README.md`

**Files:**
- Create: `researcher/README.md`

**Interfaces:**
- Consumes: Task 2 的条文（七个小节）与现有资产：`researcher/agent.md`、`researcher/mcp/api-proxy.json`、`researcher/mcp/web-fetch.json`、`researcher/skills/{web-research,web-search}/SKILL.md`、`apis/web_search.json`。
- Produces: 一份七小节的部署手册，Task 5 按它逐项核对。

- [ ] **Step 1: 写手册**

创建 `researcher/README.md`，严格按下面七个小节，事实以列出的源文件为准：

1. **这是什么 / 什么时候用**：联网调研助手，围绕一个问题搜索网页、抓取正文、输出带编号来源的中文报告。给 3~5 条典型问题（如"对比 A 与 B 两个库的差异""xx 官方文档怎么配置 TLS""某个术语的含义与出处"），并说明超出范围的请求（图片/PDF 解析、站内爬取）不做。
2. **前置依赖**：
   - Groot 运行平台（本机 <http://localhost:8080>，安装与启动见 `docs/reference/groot.md`）。
   - limbs 可执行文件：从 <https://gitee.com/moss81/limbs.git> 获取，`make build` 产出 `dist/limbs`，把绝对路径填进 `gagents.yaml` 的 `LIMBS_BIN`；细节见 `docs/reference/limbs.md` 第 7 节。
   - Groot 的 **web-search 插件**：`apis/web_search.json` 指向 `/plugins/web-search`，插件没装或没启动时搜索返回 503。
   - 模型：`agent.md` 未指定 `model`，使用 Groot 平台默认模型；要求模型支持工具调用。
   - 网络：需要访问外部网页（`web-fetch` 默认拦截内网地址）。
3. **包含的资产**：表格三组——
   - Skills：`web-research`（手写编排：检索 → 抓取 → 整理 → 输出）；`web-search`（由 `gen-skills` 生成，带生成标记，**禁止手改**）。
   - MCP：`api-proxy`（`mcp/api-proxy.json`，命令为 `LIMBS_BIN` + `api-proxy --api-dir API_DIR`，`env` 渲染 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`）；`web-fetch`（`mcp/web-fetch.json`，命令为 `LIMBS_BIN` + `web-fetch`）。
   - 全局 API：`apis/web_search.json` → 部署到 `API_DIR`，不属于本 Agent 目录。
4. **配置**：需要写进 `gagents.yaml` 的变量表（变量名 / 含义 / 怎么获取 / 是否必填）：
   - `GROOT_HOME`、`LIMBS_BIN`、`API_DIR`、`CMD_ALLOWED_DIRS`、`GROOT_URL`：模板已有，按本机情况改；`CMD_ALLOWED_DIRS` 必须指向本工程目录。
   - `GROOT_API_KEY`：Web 界面「设置 → API Keys」创建，调 `/plugins/web-search` 用。
   - `WEATHERAPI_KEY`：在 <https://www.weatherapi.com/> 注册获取。**即使本 Agent 不用天气接口也必须提供**——api-proxy 启动时校验 `API_DIR` 里所有 API 的 `$${VAR}`，任一为空整个 MCP 起不来。
   - 明确写一句：这两个值是凭证，只填本机 `gagents.yaml`，不要写进仓库任何文件；手册里用 `<your-groot-api-key>`、`<your-weatherapi-key>` 占位。
5. **部署步骤**：可复制的命令序列，逐步写预期输出：
   ```bash
   cp gagents.yaml.example gagents.yaml    # 已存在则跳过
   # 按上表填写变量，凭证留空则部署预检会中止并指出缺哪个变量
   scripts/deploy.sh --dry-run             # 预检占位符与路径，列出将同步的文件
   scripts/deploy.sh researcher apis       # 先落 apis（api-proxy 启动时要读 API_DIR），再落 Agent
   scripts/gen-skills.sh researcher web_search   # 仅当修改过 apis/web_search.json；生成物已在仓库内
   ```
   然后**重启 Groot**（`agent.md` 与 `mcp/` 只在启动时读取），并说明重启方式见 `docs/reference/groot.md`。
6. **验证**：逐项写"成功长什么样"——
   - `curl -s http://localhost:8080/web/health | jq '.checks.mcp_servers'`：`api-proxy`、`web-fetch` 两条都无 `error`，`tools_count` 均 ≥ 1。
   - `/web/tools`（请求头 `X-Agent-Name: researcher`）：能看到 `call_api` 与 `fetch` 两个工具；`/web/skills`（同头）：列出 `web-research`、`web-search`。
   - `GROOT_API_KEY=<你的 Key> tests/smoke.sh researcher`：三层都跑通输出 `结果: 通过`；没有 `GROOT_SESSION` 时第 3 层会被跳过，**跳过不等于通过**。
   - 一次真实对话：给出 `POST /chat/completions` 的 `curl` 示例，`agent_name: researcher`，`Authorization: Bearer <你的 Key>`，问题取"用一句话说明 limbs 是什么，并给出处"，预期返回中文结论 + 编号来源清单。
7. **生效方式与常见故障**：`agent.md`、`mcp/` 需重启；`skills/` 下一次调用即生效；`apis/*.json` 需重启 MCP（即重启 Groot）。故障表 4 行：
   - `/web/health` 里 `api-proxy` 的 `tools_count: 0` 且有 `fork/exec ... no such file` → `LIMBS_BIN` 路径不对或文件不可执行。
   - 部署时报 `未定义的配置变量: WEATHERAPI_KEY`／`配置变量为空` → `gagents.yaml` 漏填或留空，按第 4 节补齐。
   - 搜索返回 503 → web-search 插件未启动或 `GROOT_API_KEY` 无效。
   - 模型只用搜索摘要作答、不抓正文 → Skill 未加载（核对 `/web/skills`）或提示词被覆盖。

- [ ] **Step 2: 自检**

Run: `grep -nE 'eyJ|sk-[A-Za-z0-9]|[0-9a-f]{24,}|key=|/Users/|/Volumes/|__[A-Z][A-Z0-9_]*__' researcher/README.md`
Expected: 无输出（零命中）。若 `key=` 因 `WEATHERAPI_KEY` 之类变量名误命中，改写措辞而不是放宽规则。

- [ ] **Step 3: 清单核对**

Run: `jq -r '.name' researcher/mcp/*.json; ls researcher/skills; jq -r '.name' apis/web_search.json`
Expected: 手册第 3 节的 MCP、Skill、API 清单与输出一一对应，无遗漏、无多余。

---

### Task 4: `weather/README.md`

**Files:**
- Create: `weather/README.md`

**Interfaces:**
- Consumes: Task 2 的条文；现有资产 `weather/agent.md`、`weather/mcp/api-proxy.json`、`weather/skills/{weather-query,weather-search,weather-current,weather-forecast}/SKILL.md`、`apis/{weather_search,weather_current,weather_forecast}.json`。
- Produces: 一份七小节的部署手册，Task 5 按它逐项核对。

- [ ] **Step 1: 写手册**

创建 `weather/README.md`，结构与 Task 3 相同，事实替换为：

1. **这是什么 / 什么时候用**：查任意地点的当前实况与未来 1–3 天预报，中文回答并标注数据时间；样例问题如"北京现在多少度""明天上海要带伞吗""这周末杭州天气"。明确只支持 3 天内预报、不做历史天气与预警。
2. **前置依赖**：Groot；limbs（同 Task 3 的获取与 `LIMBS_BIN` 配置）；**WeatherAPI 账号**：<https://www.weatherapi.com/> 注册后拿到 Key（免费套餐可用，`days` 上限 3）；模型用平台默认；网络需能访问 `https://api.weatherapi.com`。
3. **包含的资产**：Skills：`weather-query`（手写编排：解析 → 消歧 → 选接口 → 提取 → 输出）、`weather-search`、`weather-current`、`weather-forecast`（后三个由 `gen-skills` 生成，禁止手改）；MCP：`api-proxy`（`mcp/api-proxy.json`，`env` 渲染 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`）；全局 API：`apis/weather_search.json`、`apis/weather_current.json`、`apis/weather_forecast.json`（部署到 `API_DIR`）。
4. **配置**：`GROOT_HOME`、`LIMBS_BIN`、`API_DIR`、`CMD_ALLOWED_DIRS`、`GROOT_URL` 按模板填；`WEATHERAPI_KEY` 必填（WeatherAPI 注册获取）；`GROOT_API_KEY` 也必填——共享 `API_DIR` 里有 `apis/web_search.json`，api-proxy 会校验它的 `$${GROOT_API_KEY}`，缺失时整个 MCP 启动失败。同样写清"只填本机 `gagents.yaml`，手册用占位符"。
5. **部署步骤**：`cp gagents.yaml.example gagents.yaml` → 填变量 → `scripts/deploy.sh --dry-run` → `scripts/deploy.sh weather apis` → `scripts/gen-skills.sh weather weather_search weather_current weather_forecast`（仅在改了对应 API 定义时）→ **重启 Groot**。
6. **验证**：`/web/health` 中 `api-proxy` 无 `error` 且 `tools_count` ≥ 1；`/web/tools`（`X-Agent-Name: weather`）能看到 `call_api`；`/web/skills` 恰好列出 4 个 Skill（`weather-query` + 3 个生成的）；`GROOT_API_KEY=<你的 Key> tests/smoke.sh weather` 输出 `结果: 通过`（无 `GROOT_SESSION` 时第 3 层跳过，跳过不等于通过）；`WEATHERAPI_KEY=<你的 Key> tests/weatherapi.sh` 覆盖接口层；一次真实对话示例：`POST /chat/completions`，`agent_name: weather`，问题"北京现在天气怎么样"，预期中文结论 + 地点/当地时间 + 具体数据。
7. **生效方式与常见故障**：同 Task 3 的生效规则。故障表 5 行：
   - `tools_count: 0` + `fork/exec ... no such file` → `LIMBS_BIN` 不对。
   - 部署报 `未定义的配置变量: WEATHERAPI_KEY` → `gagents.yaml` 漏填（注意：填了 `weather` 的 MCP 也要同步给 `researcher`，两者共享 `API_DIR`）。
   - 回答里出现"天气服务凭证无效" → WeatherAPI Key 无效（HTTP 401），重新申请或检查 `WEATHERAPI_KEY`。
   - 地名答错（如"朝阳区"返回安徽朝阳）→ Skill 的消歧步骤未执行；先 `weather_search` 确认省份/国家。
   - 返回 `truncated: true` 或回答不完整 → `days` 取大了，改用最小天数或 `weather_current`。

- [ ] **Step 2: 自检**

Run: `grep -nE 'eyJ|sk-[A-Za-z0-9]|[0-9a-f]{24,}|key=|/Users/|/Volumes/|__[A-Z][A-Z0-9_]*__' weather/README.md`
Expected: 无输出。

- [ ] **Step 3: 清单核对**

Run: `jq -r '.name' weather/mcp/*.json; ls weather/skills; jq -r '.name' apis/weather_*.json`
Expected: 手册第 3 节与输出一一对应（3 个 API、4 个 Skill、1 个 MCP）。

---

### Task 5: 收尾验证

**Files:**
- 无文件改动（只读验证与报告）；如需删除运行目录里的旧手册，先征得用户同意。

**Interfaces:**
- Consumes: Task 1-4 的产出。
- Produces: 可复述的验证结果；任何跳过项如实标注。

- [ ] **Step 1: 部署脚本回归**

Run: `bash tests/deploy-render.sh`
Expected: `结果: 通过`。

- [ ] **Step 2: dry-run 确认手册不发布**

Run: `scripts/deploy.sh --dry-run`
Expected: 输出中不出现 `researcher/README.md`、`weather/README.md`（`itemize-changes` 只列 `agent.md`、`mcp/`、`skills/` 下的条目）；退出码 0。

- [ ] **Step 3: 检查运行目录残留**

Run: `ls ~/.groot/agents/*/README.md 2>/dev/null || echo "无残留"`
Expected: 输出 `无残留`。若有残留，报告路径并**询问用户是否删除**，不自行删除。

- [ ] **Step 4: 手册脱敏复核**

Run: `grep -nE 'eyJ|sk-[A-Za-z0-9]|[0-9a-f]{24,}|key=|/Users/|/Volumes/|__[A-Z][A-Z0-9_]*__' researcher/README.md weather/README.md; echo "exit=$?"`
Expected: 无命中行，`exit=1`（grep 无匹配）。

- [ ] **Step 5: 宪法条文复核**

Run: `grep -c "README.md" CLAUDE.md`
Expected: ≥ 6（1.1 第 8 步、目录树、镜像规则、规则第 7 条、六节、七节第 6 条各一处）；人工读一遍确认没有"手册随部署发布"之类的旧表述。

- [ ] **Step 6: 冒烟（只读）**

Run: `tests/smoke.sh researcher; tests/smoke.sh weather`
Expected: 两层或三层按可用凭证执行，`结果: 通过`；若本机 MCP 仍处已知故障（`tools_count: 0`），如实记录失败项与原因，不因本次是文档改动而美化结果；明确写出哪一层被跳过。

- [ ] **Step 7: 汇报**

汇总：改了哪些文件、测试与 dry-run 的实际输出、跳过的验证层及原因、是否需要用户重启 Groot 或删除残留手册。不得使用"应该可以"这类措辞。

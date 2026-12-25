# Agent 使用手册规范设计

- 日期：2026-12-14
- 状态：草案（待用户批准）
- 范围：`CLAUDE.md` 项目宪法条文 + `researcher/README.md`、`weather/README.md`

## 一、功能设计

### 1. 意图与为什么

Agent 资产本身只描述"Agent 怎么想、用什么工具"，不含"人怎么把它跑起来"。换一台机器、换一个部署者时，需要回答的问题散落在设计文档、`apis/*.json`、`mcp/*.json`、`gagents.yaml` 和测试脚本里：要装哪个 limbs、要申请哪个外部账号、`gagents.yaml` 要加哪些变量、哪个改动要重启 Groot、跑起来以后怎么确认成功。

使用手册把这些问题收拢成一份随 Agent 一起存在的文件：读者只看它，就能把这个 Agent 从仓库部署到自己机器上并验证通过。

### 2. 目标

- 每个 Agent 目录（一级目录 + `agent.md`）都有一份 `<agent>/README.md`。
- 手册让一个没接触过该 Agent 的人完成：装依赖 → 填配置 → 部署 → 重启 → 验证，全程不需要读源码或设计文档。
- 手册内容来自该 Agent 的实际资产：`skills/`、`mcp/`、依赖的 `apis/*.json`、`gagents.yaml` 变量、`tests/smoke.sh` 覆盖范围。
- 手册是**仓库侧文档，不发布**：`scripts/deploy.sh` 同步 Agent 目录时排除根级 `README.md`，`~/.groot/agents/<name>/` 中只有 `agent.md`、`mcp/`、`skills/`。
- 手册**只写变量名与获取途径，绝不写真实凭证值**：API Key、JWT、令牌、数据库口令一律不出现；示例位置写 `<你的 WeatherAPI Key>` 这类占位描述，或直接引用 `gagents.yaml` 里的变量名。

### 3. 非目标 / 反目标

非目标：

- 不描述 Agent 的内部提示词设计与实现取舍——那是 `docs/superpowers/specs/` 的职责。
- 不复制 `docs/reference/` 的上游平台知识，只链接过去。
- 不替代 `scripts/deploy.sh` 和 `tests/smoke.sh` 的执行，只说明怎么用它们。
- 不在所有 Agent 手册里重复 LIMBS 安装步骤的完整细节：先给一次可执行的步骤，再指向 `docs/reference/limbs.md`。
- 手册不发布到运行目录，也不作为 Groot 运行期资产。

反目标（即使文件存在也算失败）：

- 手册里出现密钥、令牌、真实 API Key 或任何机器相关绝对路径。
- 只写"需要 limbs"这类结论，不写从哪下载、放在哪、怎么在 `gagents.yaml` 里指向它。
- 手册与资产不一致：skills/MCP/API 清单缺项，或列出自 `agent.md` 与 `mcp/` 里并不存在的组件。
- 只有一两句简介，读者仍需去看别的文件才知道怎么部署。
- `README.md` 被同步进 `~/.groot/agents/<name>/`，运行目录里混入仓库侧文档。

### 4. 约束

- Groot 只读取 Agent 目录下的 `agent.md`、`mcp/`、`skills/`（`refs/groot/internal/agentdir/agentdir.go`）；`README.md` 是仓库侧文档，部署时排除，运行目录里不出现它。
- 部署排除用 rsync 锚定规则 `--exclude '/README.md'`，只作用于 Agent 目录根，不影响 `skills/` 下的同名文件；`apis/` 复用同一组 rsync 参数，排除项对无 README 的目录无副作用。
- `deploy.sh` 只增量覆盖、不删除目标目录多余文件，因此**早先已部署**的 Agent 目录若已有 `README.md`，需人工删除一次；新部署不受影响。
- 遵守第六节安全约束，且比它更严：手册里凭证只出现**变量名**，不出现值、不出现值的片段或前缀；示例值一律用尖括号占位（`<your-weatherapi-key>`、`<在 Web 界面创建的 API Key>`），不得从本机 `gagents.yaml` 抄任何真实内容。
- 手册中不得出现机器相关绝对路径，路径一律用 `gagents.yaml` 变量名或 `~/.groot` 这类通用位置表达。
- 手册中展示配置项时用裸变量名（反引号包裹，如 `WEATHERAPI_KEY`），不使用 `__UPPER__` 占位符语法，避免与部署渲染语法混淆。
- 遵守第六节安全约束：凭证只出现变量名，不出现值；不在手册中写机器路径，路径一律用 `gagents.yaml` 变量名或 `~/.groot` 这类通用位置表达。
- 文档语言为中文，与仓库其它文档一致。

### 5. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| A. `<agent>/README.md`（选中） | 手册与 Agent 资产同目录，部署时排除 | 读者打开 Agent 目录即见；与"一个 Agent 一个目录"的镜像规则一致；运行目录保持纯净 |
| B. `docs/manuals/<agent>.md` | 手册集中在 docs 下 | docs 是工程目录、不部署；Agent 与其说明分离，新增 Agent 时容易漏写 |
| C. 手册写进 `agent.md` 正文前的注释 | 单文件 | `agent.md` 正文会进模型上下文，部署说明会污染系统提示词 |

选 A：手册属于 Agent 的交付文档但不属于运行期资产，放同目录便于维护，`deploy.sh` 排除根级 `README.md` 保证不发布。

### 6. 设计

#### 6.1 手册位置与命名

`<agent-name>/README.md`。文件名固定为 `README.md`，与 Agent 目录同级，不进入 `skills/`、`mcp/`。

#### 6.2 手册必须包含的小节

按顺序，小节标题可微调，内容不可缺：

1. **这是什么 / 什么时候用** —— 一句话用途 + 典型问题样例（3~5 条）。
2. **前置依赖** —— Groot 与 limbs 的版本/来源；需要的外部账号与密钥（说明去哪申请）；需要配置的模型名；是否需要 Python 插件（`/plugins/{name}`）；网络可达性要求。
3. **包含的资产** —— 表格列出本 Agent 的 skills（名称 + 触发场景）、MCP（配置文件名 + 指向的可执行文件 + 依赖的全局 API 名）、以及依赖的 `apis/*.json`（注明"全局，部署到 `API_DIR`"）。
4. **配置** —— 需要写进 `gagents.yaml` 的变量表（变量名 / 含义 / 怎么获取 / 是否必填），以及需要注入 Groot 进程环境的环境变量（`${VAR}` 形式）。只给变量名与获取途径，不给值；示例命令中用 `<your-weatherapi-key>` 之类的占位符，并提示"填本机 `gagents.yaml`，不要写进仓库"。
5. **部署步骤** —— 可直接复制的命令序列：`cp gagents.yaml.example gagents.yaml` → 填变量 → `scripts/deploy.sh --dry-run` → `scripts/deploy.sh <agent>` → 重启 Groot；涉及 api-proxy 时补 `scripts/gen-skills.sh`；每一步写清预期输出。
6. **验证** —— `GET /web/health`（免认证，看 MCP `error` 与 `tools_count`）、`/web/tools` 与 `/web/skills`（`X-Agent-Name` 头）、`tests/smoke.sh <agent>`、（有 Key 时）一次真实对话的请求样例与预期；逐项写"成功长什么样"。
7. **生效方式与常见故障** —— 哪些改动需重启（`agent.md`、`mcp/`、API 定义）、哪些热生效（`skills/`）；3~5 条常见失败现象 → 原因 → 处理（如 `tools_count: 0`、`未定义的配置变量`、401/1006 类接口错误）。贴示例报错时必须先脱敏：删除报文里出现的 Key、token、完整请求 URL 中的 `key=` 参数，用 `<redacted>` 代替。

#### 6.3 `CLAUDE.md` 的改动点

1. **第 1.1 节（Agent 构建方法）**：现有 7 步之后补第 8 步"写使用手册"，说明手册写什么、什么时候写（设计文档之后、交付之前）。
2. **第三节目录树与规则**：目录树中 Agent 目录下增加 `README.md  # 使用手册（不参与 Groot 加载）`；规则新增一条：每个 Agent 目录必须有 `README.md`，缺失即视为该 Agent 未完成。
3. **第七节（开发与验证流程）**：新增一条完成定义：新增 Agent 或改动其依赖（skills/MCP/API/配置变量/部署方式）时，同步更新 `<agent>/README.md`；手册与实际资产不一致按缺陷处理。
4. **镜像规则补充一句**：Agent 目录下的 `README.md` 是仓库侧文档，`scripts/deploy.sh` 同步时排除，不进入 `~/.groot/agents/<name>/`；Groot 也不读取它。
5. **第六节（安全约束）补充一条**：使用手册只写变量名与获取途径，**不得出现任何真实凭证值**（含报错示例、示例命令 URL 中的 Key、token），一律用 `<your-xxx-key>` / `<redacted>` 占位。

#### 6.4 `scripts/deploy.sh` 的改动

- `RSYNC` 数组增加 `--exclude '/README.md'`（锚定 Agent 目录根），与现有 `--exclude '.DS_Store'`、`--exclude '.gitkeep'` 并列。
- 部署输出增加一行提示：仓库侧文档（`README.md`）不随 Agent 发布；若目标目录已有旧的 `README.md`，需人工删除（脚本保持"只增量覆盖、不删多余文件"的既有语义）。
- `tests/deploy-render.sh` 新增场景：Agent 目录放一份 `README.md`，部署后断言目标目录**没有** `README.md`，同时 `agent.md`、`mcp/` 正常落到目标目录。脚本改动按 `CLAUDE.md` 0.2 第 2 条做红/绿：先加断言跑出失败，再改 `deploy.sh` 跑通。

#### 6.5 首批手写的手册

- `researcher/README.md`：依赖 limbs `api-proxy`（`web_search.json`）与 `web-fetch`；需要 `GROOT_API_KEY`（Web 界面创建）；验证覆盖 `web-research`、`web-search` 两个 skill。
- `weather/README.md`：依赖 limbs `api-proxy`（`weather_search.json`、`weather_current.json`、`weather_forecast.json`）；需要 `WEATHERAPI_KEY`（<https://www.weatherapi.com/> 申请）与 `GROOT_API_KEY`；注意 `API_DIR` 全局共享，api-proxy 启动时会校验目录内**所有** API 的 `$${VAR}`。

手写内容以各自 `agent.md`、`mcp/*.json`、`skills/*/SKILL.md`、`apis/*.json` 和既有设计文档为事实来源，不臆造未实测的步骤。

### 7. 验证方式

本次改动是文档、宪法条文与一处部署脚本，可自动化的部分按 TDD 走：

- `bash tests/deploy-render.sh` 全场景通过，其中新场景确认 `README.md` 不进目标目录、其余资产照常部署。
- `scripts/deploy.sh --dry-run` 的 `itemize-changes` 输出中不出现 `<agent>/README.md`。
- `grep` 复核两份手册不含密钥值：检查 JWT 形态（`eyJ`）、常见 Key 前缀（`sk-`）、长十六进制串（`[0-9a-f]{24,}`）、`key=` 带值、以及任何机器绝对路径（`/Users/`、`/Volumes/`）。
- 逐份手册对照该 Agent 的 `mcp/*.json`、`skills/`、`apis/*.json` 核对清单完整性。
- 手册中的验证命令实际跑一遍（`tests/smoke.sh <agent>`；需要 Key 的项在无凭证时明确标注为"未执行"，不得写成通过）。

## 二、迭代说明

- 新增：`<agent>/README.md` 作为 Agent 的必要交付物（仓库侧文档，不发布），写入 `CLAUDE.md` 第 1.1、三、七节。
- 新增：`researcher/README.md`、`weather/README.md` 两份手册。
- 调整：`scripts/deploy.sh` 的 rsync 增加 `--exclude '/README.md'`，Agent 手册不再同步到 `~/.groot/agents/<name>/`，并在部署提示里说明。
- 调整：`tests/deploy-render.sh` 增加"README.md 不随部署"的断言场景。
- 调整：`CLAUDE.md` 第三节目录树与规则补充 `README.md` 条目；第七节完成定义补充手册同步要求。
- 不新增独立的"手册存在性"校验脚本：按用户决定，该项靠宪法条文与评审约束。
- 未改动：现有 `agent.md`、`skills/`、`mcp/`、`apis/`、`tests/smoke.sh`。

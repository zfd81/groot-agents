# 将 gagents 的三个 Groot Agent 迁移到 groot-agent-dev 工作区

## 一、功能设计

把 `gagents` 仓库中的 `researcher`、`weather`、`office-worker` 三个 Agent 及其 `apis/` 全局 API 定义迁移到 `groot-agents` 工作区，并改用 `groot-agent-dev` 技能的 `./ga` 工具链维护。

### 目标

- 工作区按 `groot-agent-dev` 契约初始化：`.groot-agent.yaml`（本机唯一配置，git 忽略）、`./ga`、`AGENTS.md`、`CLAUDE.md`、`.gitignore`。
- 三个 Agent 目录包含 `agent.md`、`README.md`、`mcp/*.json`、`skills/*/SKILL.md`（含 `make-pdf/templates/report.html`）；全局 API 定义放工作区根 `apis/`。
- 本机专用值（路径、凭证、下载模板）只出现在 `.groot-agent.yaml`；仓库资产保留 `__VAR__` 占位符。
- 每个 Agent 的 `README.md` 按 `readme-spec.md` 的 7 个核心章节重写，命令统一为 `./ga check` / `./ga gen-skills` / `./ga deploy` / `./ga smoke`。
- 迁移后 `./ga check`、`./ga deploy`、`./ga smoke` 通过。

### 非目标

- 不改动任何 Agent 的业务提示词、Skill 行为、MCP 参数或 API 定义（内容原样迁移）。
- 不迁移旧 `scripts/` 与 `tests/` 脚本：部署、生成 Skill、冒烟由技能脚本替代；原 `tests/` 里的接口验收脚本不属于 `groot-agent-dev` 标准结构，需要时可在后续单独恢复。
- 不迁移 `docs/reference/` 环境快照（含机器路径与过时探测记录）；保留 `docs/superpowers/{specs,plans}/` 历史设计文档供追溯。
- 不自动重启 Groot，重启由用户确认后执行。

### 方案选择

- **方案 A（采用）**：在目标目录运行技能 `init.sh` 初始化工作区，逐个迁移 Agent 资产与 `apis/`，重写 README 与本地配置，最后用 `./ga check/deploy/smoke` 验证。
- **方案 B**：直接把 gagents 目录整体复制后改写脚本路径；会残留 `gagents.yaml`、旧 `scripts/*.sh`、旧 `tests/` 与旧 README 命令，不符合技能契约，放弃。

### 关键决策

- 本机配置写到 `groot-agents/.groot-agent.yaml`：`GROOT_HOME`、`GROOT_URL`、`GROOT_API_KEY`、`LIMBS_BIN`、`API_DIR`、`CMD_ALLOWED_DIRS`（改为新工作区根）、`WEATHERAPI_KEY`、`OWI_BIN`、`DOC_OUTPUT_DIR`、`DOC_LINK_TEMPLATE`。
- `apis/web_search.json` 与 `apis/weather_*.json` 原样保留；重新运行 `./ga gen-skills` 校验生成的 Skill 与源定义一致。
- 生成物 Skill（`web-search`、`weather-search`、`weather-current`、`weather-forecast`）保持 `gen-skills` 输出，不手改。
- `office-worker-mcp` 本机未安装时，`OWI_BIN` 先指向 README 约定的虚拟环境路径；实际部署后需按 README 安装依赖才能使该 MCP 启动。

### 验收

- `./ga check` 输出 `结果: 通过`。
- `./ga deploy researcher weather office-worker apis` 成功，部署目标内无未渲染 `__VAR__`。
- `./ga smoke researcher`、`./ga smoke weather` 至少健康层与 API 层通过；Web 层无 `GROOT_SESSION` 时如实标注跳过。
- `./ga smoke office-worker` 在重启 Groot 并安装 `office-worker-mcp` 后通过（未重启前报 `Unknown agent` 属预期）。

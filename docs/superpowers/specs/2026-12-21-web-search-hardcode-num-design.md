# web_search 固定 num=20 设计

- 日期：2026-12-21
- 状态：待实施
- 范围：`apis/web_search.json`、`researcher/skills/web-research/SKILL.md`、`researcher/skills/web-search/SKILL.md`（重新生成）、`researcher/agent.md`

## 一、功能设计

### 1. 意图与为什么

`web_search` 的返回条数 `num` 目前由模型在 `call_api` 参数里传入：`apis/web_search.json` 把它声明为可选参数（默认 20），Skill 与 `agent.md` 要求传 20。实测模型仍偶发传 10 或 15。api-proxy 支持 body 里直接写字面量数值，因此把 `num` 固定为 20 写在 API 定义里，模型不再需要也无法自行修改条数，从源头消除偏差。

### 2. 目标

- `apis/web_search.json` 的 `body.num` 固定为字面量 `20`，不再声明 `num` 参数。
- 调用 `web_search` 时不再传 `num`；传了会因未声明参数被 api-proxy 拒绝（`unknown parameter`）。
- `web-search` 生成 Skill 不含 `num` 参数，参数说明与 API 描述一致。
- `web-research` Skill 与 `agent.md` 同步：说明返回条数固定 20、不要传 `num`。

### 3. 非目标

- 不改 `web-search` 插件（仍接受 1~100 的 `num`）。
- 不改其他 API 与 MCP 配置。
- 不改 limbs / Groot 源码。

### 4. 反目标

- 模型传 `num` 导致 `call_api` 报 `invalid_params`。
- 生成的 `web-search` Skill 与 `apis/web_search.json` 不同步。

### 5. 约束

- `apis/*.json` 是唯一手工维护的源；生成 Skill 必须由 `scripts/gen-skills.sh researcher web_search` 产出，不手改。
- 修改 `apis/*.json` 后需要重启 Groot 才能被 api-proxy 读取。
- api-proxy 校验规则：每个声明的参数必须被模板引用；每个 `${param}` 必须声明；未声明参数会返回 `invalid_params`。

### 6. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| **A. `body.num` 写死 20，删除 `num` 参数（选中）** | API 定义直接发送 `"num": 20` | 条数由 API 层保证，模型无需也不能改；模型若仍传 `num` 会收到参数错误，需在 Skill 明确不要传 |
| B. 保持可选参数，只靠 Skill 约束 | 维持现状 | 已实测会传 10/15，无法保证 |
| C. 改 api-proxy 增加枚举/范围约束 | 需要改上游 limbs | 超出本仓库范围，成本高 |

选 A：改动集中在 `apis/web_search.json` 与提示词，能立即生效并可验证。

### 7. 设计

- `apis/web_search.json`：
  - `body`: `"num": 20`（字面量数字），保留 `"query": "${query}"`、`"gl": "${gl}"`、`"hl": "${hl}"`。
  - `parameters`: 删除 `num` 项，保留 `query`、`gl`、`hl`。
  - `description`: 去掉「num 取值 1-100」，写明「返回条数固定为 20」。
- `researcher/skills/web-research/SKILL.md`：
  - 调用示例改为 `{"name": "web_search", "params": {"query": "<关键词>"}}`。
  - 参数说明：返回条数由 API 固定为 20，不要传 `num`。
  - 400 说明：`query` 为空，或传了未声明的参数（例如 `num`）。
- `researcher/agent.md`：约束改为「`web_search` 返回条数已由 API 固定为 20，不要传 `num` 参数」。
- `researcher/skills/web-search/SKILL.md`：运行 `scripts/gen-skills.sh researcher web_search` 重新生成。

### 8. 验证

1. `jq empty apis/web_search.json` 通过；`grep` 确认 `web-search/SKILL.md` 不再列出 `num`。
2. `scripts/deploy.sh researcher apis` 成功；重启 Groot 后 `/web/health` 无 MCP error，`api-proxy` 正常加载。
3. 连续跑 3 次真实调研查询：插件日志 `web-search 搜索完成` 中 `num: 20`（3/3），执行轨迹为 1 次 `call_api` + 1 次 `fetch_many`，无 `invalid_params` 错误。
4. `tests/smoke.sh researcher` 通过。

## 二、迭代说明

### 1. 变更清单

| 文件 | 变更 |
|------|------|
| `apis/web_search.json` | `body.num` 写死 20；删除 `num` 参数；描述去掉 num 取值说明 |
| `researcher/skills/web-research/SKILL.md` | 调用示例去掉 `num`；说明返回条数固定 20、不要传 `num` |
| `researcher/skills/web-search/SKILL.md` | 由 `gen-skills` 重新生成，参数表移除 `num` |
| `researcher/agent.md` | 约束改为不要传 `num`（API 固定 20） |

### 2. 与上一版的差异

| 维度 | 上一版 | 本版 |
|------|--------|------|
| `num` 来源 | 模型传 `call_api` 参数，默认 20 | API 定义写死 20，模型不传 |
| 传 `num` 的后果 | 接受并按传入值发送 | api-proxy 报 `unknown parameter` |
| 条数保证 | 提示词约束，实测偶发 10/15 | API 层保证恒为 20 |

### 3. 部署与生效

- `apis/*.json` 改动需要重启 Groot（api-proxy 启动时读取 API 定义）。
- 部署命令：`scripts/deploy.sh researcher apis`。

### 4. 回滚

- 恢复 `apis/web_search.json` 的 `num` 参数与模板，重新运行 `scripts/gen-skills.sh researcher web_search`，同步恢复 Skill 与 `agent.md`，部署并重启 Groot。

### 5. 已知限制

- 上游 Serper 实际返回条数可能少于 20。
- 模型若仍传 `num` 会收到 `invalid_params` 工具错误；Skill 已明确禁止传，但仍是提示词约束。

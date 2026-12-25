# researcher 搜索回归缺陷修复设计

- 日期：2026-12-21
- 状态：待实施
- 范围：`researcher/skills/web-research/SKILL.md`、`researcher/agent.md`

## 一、功能设计

### 1. 意图与为什么

对本地 Groot 中的 `researcher` 做 5 次真实调研回归，核心流程（1 次搜索 + 1 次 `fetch_many`）稳定，但发现 4 类可修复缺陷：

1. `web_search` 的 `num` 不稳定：5 次里 2 次没有按 Skill 示例传 20（分别传了 10、15）。
2. 最终回答前出现过程说明：5 次里 3 次在 `## 结论` 前输出了「我先加载调研 Skill…」这类旁白，与输出格式冲突。
3. 模型把搜索未返回的 URL（RFC 页面）自行加入 `fetch_many`，一次 `fetch_many` 输出从常规 1.5~3.8 万字符涨到 8.7 万字符，token 涨到 4.49 万。
4. 来源编号沿用 `fetch_many` 的输入下标，出现 `[1][2][3][7][8][10]` 跳号；另有一次在 `fetch_many` 判定超时后用 `fetch` 重试同一站点首页，属于对 `Failed` URL 的重试。

以上都是提示词约束不够明确导致的执行偏差，需要把规则写死在 `web-research` Skill 中。

### 2. 目标

- `web_search` 调用固定 `num: 20`，不得改为其他值。
- `fetch_many` 的 `urls` 只取本次搜索 `results` 中的有效 URL，不自行补充搜索未返回的 URL。
- `fetch_many` 返回 `Failed` 后不得用 `fetch` 或其他方式重试（包括同站其他路径）；`fetch` 仅用于用户直接给出单个链接的场景。
- 报告来源编号从 `[1]` 开始连续编号、无跳号；不沿用 `fetch_many` 输出里的输入下标。
- 最终回复只包含报告正文，从 `## 结论` 开始，不输出工具调用前的旁白。
- 核心流程保持 1 次 `web_search` + 1 次 `fetch_many`。

### 3. 非目标

- 不改 `apis/web_search.json`、`researcher/mcp/*.json`、`agent.md` 与 `web-search` 生成 Skill。
- 不改 Groot 与 limbs 源码。
- 不改变搜索、抓取失败的分支逻辑。

### 4. 反目标

- 为了消除旁白而改变输出结构（结论 / 详细说明 / 来源）。
- 为减少 token 而丢弃搜索返回的候选页面。

### 5. 约束

- 遵守 `CLAUDE.md` 第四、五节：Skill 目录名与 `name` 一致，`description` 写清触发场景。
- 修改 Skill 后通过 `scripts/deploy.sh researcher` 同步到 `~/.groot/agents/researcher/`；Skill 实时生效。

### 6. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| **A. 在 `web-research` Skill 写死 5 条硬规则（选中）** | 在对应步骤加禁止/必须措辞 | 改动集中在一个 Skill，可立即验证 |
| B. 改 `apis/web_search.json` 去掉 `num` 参数 | API 层固定 20 | 模型仍可能不传或报错，且要重新生成 Skill、重启 Groot，超出范围 |
| C. 改 Groot 输出拼装 | 宿主层过滤旁白 | 需改上游代码，超出本仓库边界 |

选 A：缺陷都来自模型未遵守 Skill，最小改动是在 Skill 中写死可检查的规则。

### 7. 设计

`researcher/agent.md` 输出要求增加一条：最终回答只包含报告正文，直接从 `## 结论` 开始；不要在调用工具前输出过程说明或旁白。约束中补充：调用 `web_search` 时固定传 `num: 20`，不要改成其他值。

`researcher/skills/web-research/SKILL.md` 增加以下措辞：

- 「2. 搜索」：
  - `num` 必须显式传 20，不要改成 10、15 等其他值。
  - `fetch_many` 的 `urls` 只取本次搜索 `results` 中的有效 URL，不要自行补充搜索未返回的 URL。
- 「3. 批量抓取」：
  - 重写 `fetch` 条目：`fetch` 只用于用户直接给出单个链接的场景；`fetch_many` 返回 `Failed` 后不要用 `fetch` 或其他方式重试这些 URL（包括同站其他路径）。
- 「4. 整理」：
  - 报告里的 `[n]` 从 `[1]` 开始连续编号，按首次引用顺序分配；不要沿用 `fetch_many` 输出里的输入下标，也不要跳号。
- 「5. 输出」：
  - 最终回复只包含报告正文，从 `## 结论` 开始；不要在工具调用前或正文前输出过程说明（如「我先加载 Skill」「正在搜索」）。
  - 引用规则中补充：来源编号必须连续无跳号，`[n]` 与「来源」清单一一对应。
  - 引用规则补充：未列入「来源」的页面不要在正文或说明里用 `[n]` 指代。

### 8. 验证

1. `scripts/deploy.sh researcher` 成功，部署目录的 Skill 与仓库一致。
2. 连续跑 3 次真实调研查询，每次检查：
   - 执行轨迹为 1 次 `skill` + 1 次 `call_api` + 1 次 `fetch_many`，没有 `fetch` 或第二次搜索；
   - 插件日志 `web-search 搜索完成` 中 `num: 20`；
   - 回答以 `## 结论` 开头（无旁白），来源编号连续无跳号，「未能抓取」不含在来源中。
3. `tests/smoke.sh researcher` 通过。

## 二、迭代说明

### 1. 变更清单

| 文件 | 变更 |
|------|------|
| `researcher/skills/web-research/SKILL.md` | 写死 `num: 20`、URL 只来自搜索、禁止 `fetch` 重试、编号连续、禁止旁白五条规则 |
| `researcher/agent.md` | 输出要求补充禁止旁白；约束补充固定 `num: 20` |

### 2. 与上一版的差异

| 维度 | 上一版 | 本版 |
|------|--------|------|
| `num` | 只在示例里写 20 | 明确必须传 20，不得改其他值 |
| `fetch_many` 的 URL 来源 | 只说把该次搜索的有效 URL 放进去 | 明确只取搜索 `results`，不自行补充 |
| `fetch` 重试 | 只说用于单页场景 | 明确禁止重试 `Failed` 中的 URL |
| 来源编号 | 按首次引用顺序分配 | 明确从 `[1]` 连续编号、不沿用输入下标、不跳号 |
| 输出开头 | 只有模板 | 明确只输出报告正文、不输出旁白 |

### 3. 部署与生效

- `scripts/deploy.sh researcher` 后 Skill 下一次请求即生效，无需重启 Groot。

### 4. 回滚

- 恢复 `researcher/skills/web-research/SKILL.md` 原内容并重新 `scripts/deploy.sh researcher`。

### 5. 已知限制

- 提示词约束只能降低模型违规概率；若模型仍不遵守，需要在后续迭代中进一步调整措辞或考虑宿主侧校验。

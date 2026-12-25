# researcher 搜索条数调整为 20 设计

- 日期：2026-12-20
- 状态：待实施
- 范围：`apis/web_search.json`、`researcher/skills/web-research/SKILL.md`、`researcher/skills/web-search/SKILL.md`（重新生成）、`researcher/README.md`

## 一、功能设计

### 1. 意图与为什么

researcher 单次调研只调用 1 次 `web_search`。为了让这一次搜索覆盖更多候选页面，搜索请求的返回条数 `num` 设为 20，候选抓取上限随之设为 20 条；`fetch_many` 的 `--many-max-urls` 已经是 20，无需改动。

### 2. 目标

- `web_search` 调用的 `num` 为 20；`apis/web_search.json` 的 `num` 默认值同步为 20。
- `web-search` Skill 由 `limbs api-proxy gen-skills` 重新生成，参数表默认值显示 20。
- 候选条目默认全部抓取；只有超过 20 条时才截取前 20 条。
- 每次调研仍是 1 次搜索 + 1 次 `fetch_many`。

### 3. 非目标

- 不修改 `mcp/*.json` 启动参数（`--many-max-urls 20`、`--page-chars 12000` 保持不变）。
- 不修改搜索失败处理与输出格式。
- 不手改生成的 `web-search/SKILL.md`。

### 4. 反目标

- 搜索返回条数与候选抓取上限不一致。
- `web-search/SKILL.md` 与 `apis/web_search.json` 不同步。

### 5. 约束

- `apis/*.json` 是唯一手工维护的源；`web-search/SKILL.md` 只能由 `gen-skills` 生成。
- `num` 允许范围 1~100；`fetch_many` 单次最多 20 个 URL，因此候选上限不超过 20。

### 6. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| **A. `num` 20 + 候选上限 20（选中）** | 调用与 API 默认值都改为 20，候选上限同步为 20 | 与 `--many-max-urls 20` 对齐；最坏上下文 20 × 12000 = 240000 字符 |
| B. 只改 Skill 调用为 20，候选上限保持 10 | API 默认值不变 | 搜索多出的条目被丢弃，改动无实际收益 |
| C. 调高 `--many-max-urls` 并超过 20 | 同时改 MCP 参数 | 超出本次需求，上下文风险更高 |

选 A：与现有 `fetch_many` 能力上限一致，不新增 MCP 参数改动。上游 Serper 实际返回条数可能仍少于 20，以实际返回为准。

### 7. 设计

- `apis/web_search.json`：`num` 的 `default` 改为 `20`，参数说明改为「返回结果条数，1-100，默认 20」。
- `researcher/skills/web-research/SKILL.md`：调用示例 `"num": 20`；候选说明改为「候选条目默认全部抓取；只有超过 20 条时才截取前 20 条」。
- `researcher/skills/web-search/SKILL.md`：用 `limbs api-proxy gen-skills` 按更新后的 `apis/web_search.json` 重新生成。
- `researcher/README.md`：排错项中「搜索返回了 7~10 条」改为不限具体条数的表述。

### 8. 验证

1. `jq empty apis/web_search.json` 通过。
2. `grep` 确认 `web-research/SKILL.md` 的 `num` 为 20、候选上限为 20；`web-search/SKILL.md` 参数表默认值为 20 且生成标记仍在。
3. `scripts/deploy.sh --dry-run researcher` 与 `tests/smoke.sh researcher`（需要本机 `gagents.yaml` 与运行中的 Groot；缺失时记录跳过）。
4. 重启 Groot 后（api-proxy 启动时读取 API 定义）再跑真实对话验证；重启需用户确认。

## 二、迭代说明

### 1. 变更清单

| 文件 | 变更 |
|------|------|
| `apis/web_search.json` | `num` 默认值 10 → 20，参数说明同步 |
| `researcher/skills/web-research/SKILL.md` | 调用示例 `num` 10 → 20；候选上限 10 → 20 |
| `researcher/skills/web-search/SKILL.md` | 由 `gen-skills` 重新生成，`num` 默认值 10 → 20 |
| `researcher/README.md` | 排错项去掉「7~10 条」的固定描述 |

### 2. 与上一版的差异

| 维度 | 上一版 | 本版 |
|------|--------|------|
| 搜索 `num` | 10 | 20 |
| 候选抓取上限 | 10 | 20 |
| 单次调研上下文上限 | 120000 字符 | 240000 字符 |

### 3. 部署与生效

- `apis/*.json` 与 `mcp/*.json` 需要重启 Groot 生效；`skills/` 实时扫描。
- 部署命令：`scripts/deploy.sh researcher apis`。

### 4. 回滚

- 恢复上述文件到本版之前的状态，重新部署并重启 Groot。

### 5. 已知限制

- 上游 Serper 实际返回条数可能少于 `num`，之前实测 `num` 10/20/30 均为 7~10 条；若上游给满 20 条，单次抓取最坏 240000 字符，可能接近模型上下文上限。

# groot 默认 Agent MCP 修复与 web-research 失败来源措辞收紧设计

- 日期：2026-12-20
- 状态：待实施
- 范围：`~/.groot/agents/groot/mcp/api-proxy.json`（本机运行配置）、`researcher/skills/web-research/SKILL.md`

## 一、功能设计

### 1. 意图与为什么

1. 默认 Agent `groot` 的 `api-proxy` MCP 配置指向旧版 limbs 二进制且没有注入凭证环境变量，`/web/health` 报 `transport closed`、`tools_count: 0`，导致 `tests/smoke.sh` 健康检查失败。需要让它与 researcher 使用同一份可用的 api-proxy 配置。
2. 实测 researcher 回答时，把 `fetch_many` 返回在 `Failed` 中的超时 URL 写进了「来源」和正文引用（同时又在「未能抓取」里列出）。`web-research` Skill 已有禁止规则，但需要更明确、可执行的表述来约束输出。

### 2. 目标

- `~/.groot/agents/groot/mcp/api-proxy.json`：`command` 指向 `/Users/zhangfengda/workspace/limbs/dist/limbs`，`args` 为 `api-proxy --api-dir /Users/zhangfengda/.groot/api`，`env` 注入 `GROOT_API_KEY` 与 `WEATHERAPI_KEY`（取本机 `gagents.yaml` 的值），其余字段保持不变；修改前备份原文件。
- `web-research` Skill 明确：
  - 只有 `fetch_many` 成功页正文能作为事实依据与 `[n]` 来源；
  - 搜索结果 `snippet` 只能用于挑选页面，不写进正文、不作为来源；
  - `Failed` 中的 URL 只能出现在「未能抓取」小节，`[n]` 编号不得分配给它，正文也不得展开其内容；
  - 输出前增加逐条核对步骤。
- 重启 Groot 后 `/web/health` 无 MCP error，`tests/smoke.sh researcher` 健康检查通过。

### 3. 非目标

- 不改 `apis/*.json`、`researcher/mcp/*.json` 与 `researcher/agent.md`。
- 不改 `weather` Agent 的 MCP 配置。
- 不改 Groot 源码。

### 4. 反目标

- 把 Key 明文写进仓库文件或日志。
- Skill 中仍留下「可以引用摘要」或「失败页可以编号」的解释空间。

### 5. 约束

- Groot 的 MCP 配置只在启动时读取，改完必须重启。
- `gagents.yaml` 已 git 忽略，凭据只存在其中。
- 遵守 `CLAUDE.md` 第六节安全约束：不打印、不提交密钥。

### 6. 方案比较与选择

| 方案 | 做法 | 取舍 |
|------|------|------|
| **A. 把 groot 的 api-proxy 改成与 researcher 同款的可用配置（选中）** | 指向新 limbs、绝对 api-dir、注入两个环境变量 | 与 researcher 一致，`/web/health` 恢复健康，`tests/smoke.sh` 可通过 |
| B. 只在 groot 配置里删掉 api-proxy | 健康检查同样无报错 | 默认 Agent 失去 `call_api` 能力，不符合修复意图 |

### 7. 设计

#### 7.1 `~/.groot/agents/groot/mcp/api-proxy.json`

- 备份为同目录 `api-proxy.json.bak-2026-12-20`（`--api-dir` 只扫描 `.json`，不影响加载）。
- 内容改为：

```json
{
  "name": "api-proxy",
  "type": "stdio",
  "description": "HTTP API 代理 MCP",
  "isActive": true,
  "command": "/Users/zhangfengda/workspace/limbs/dist/limbs",
  "args": ["api-proxy", "--api-dir", "/Users/zhangfengda/.groot/api"],
  "env": {"GROOT_API_KEY": "<gagents.yaml 中的值>", "WEATHERAPI_KEY": "<gagents.yaml 中的值>"}
}
```

#### 7.2 `web-research` Skill 措辞

- 「2. 搜索」：候选判断只用 `snippet`，结论只用抓取正文。
- 「4. 整理」：新增「只有成功页正文能产生事实与 `[n]` 引用；`snippet` 与 `Failed` 页不得产生 `[n]`」。
- 「5. 输出」：重写「`Failed` 中的 URL 不出现在正文引用与来源清单里」为：
  - 「来源」只列成功抓取且被正文引用的页面，每个编号对应成功页的 front matter；
  - `Failed` 中的 URL 不分配 `[n]`，不出现在「结论」「详细说明」「来源」，只在「未能抓取」按「URL — 错误码」列出；
  - 即使失败页的标题或搜索摘要看似相关，也不得据此写结论或补写来源；
  - 输出前逐条核对每个 `[n]` 都能在成功页里找到对应 front matter，且「来源」中没有「未能抓取」里的 URL。
- 「6.1」的失败码表：永久失败行补充「只进『未能抓取』，不编号、不引用」。

### 8. 验证

1. `jq empty ~/.groot/agents/groot/mcp/api-proxy.json`。
2. 重启 Groot 后 `/web/health` 无 MCP error，`api-proxy` 的 `tools_count` ≥ 1。
3. `tests/smoke.sh researcher` 健康检查通过（Web 层无 Cookie 时跳过并记录）。
4. 再跑一次真实调研问题，检查执行轨迹仍为 1 次 `call_api` + 1 次 `fetch_many`，且回答的「来源」中没有「未能抓取」的 URL。

## 二、迭代说明

### 1. 变更清单

| 文件 | 变更 |
|------|------|
| `~/.groot/agents/groot/mcp/api-proxy.json` | 指向新 limbs、绝对 api-dir、注入两个凭证变量；原文件备份 |
| `researcher/skills/web-research/SKILL.md` | 收紧失败页与摘要的引用规则，输出前增加核对步骤 |

### 2. 与上一版的差异

| 维度 | 上一版 | 本版 |
|------|--------|------|
| 默认 Agent `api-proxy` | 旧二进制、无凭证 env，启动失败 | 新二进制、绝对 api-dir、凭证 env，正常加载 |
| 失败页引用 | 只有一句禁止规则 | 明确失败页不编号、不进正文与来源、只能用摘要挑页面，并加输出前核对 |

### 3. 部署与生效

- groot MCP 配置改动与 `agent.md` 一样需要重启 Groot。
- `web-research` Skill 改动在 `scripts/deploy.sh researcher` 后实时生效。

### 4. 回滚

- 恢复 `api-proxy.json.bak-2026-12-20` 并重启 Groot；恢复 Skill 原文并重新部署。

### 5. 已知限制

- Skill 措辞只能降低模型违规概率，不能绝对保证；每次调研仍需按输出核对规则检查。

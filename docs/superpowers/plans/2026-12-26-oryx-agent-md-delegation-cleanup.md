# oryx agent.md 委派内容清理实施计划

日期：2026-12-26

1. 更新设计文档 `docs/superpowers/specs/2026-12-26-oryx-design.md`，记录新资产契约下的改动。
2. 重写 `oryx/agent.md`：保留 `agents: [office-worker, researcher, weather]`、三个 Skill 路由与
   自身职责/边界/语言/输出/约束；删除 `call_agent`、`agent_name`/`task`、可委派名单、按场景
   委派路由与「委派要求」等委派内容；把原「保留原始关键词」改写为通用转述约束。
3. 用 grep 校验 `oryx/agent.md` 不再出现委派内容关键词。
4. 运行 `./ga check oryx`。
5. 运行 `./ga deploy --dry-run oryx` 与 `./ga deploy oryx`。
6. 提醒用户重启 Groot；运行 `./ga smoke oryx` 并如实记录缺凭证跳过的层。

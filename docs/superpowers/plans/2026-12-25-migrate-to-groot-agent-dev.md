# 迁移实施计划

1. 初始化工作区：运行技能 `init.sh`，补齐 `.groot-agent.yaml` 本机变量。
2. 迁移资产：复制三个 Agent 的 `agent.md`、`mcp/`、`skills/` 与 `apis/*.json`；保留历史 `docs/superpowers/`。
3. 按 `readme-spec.md` 重写三个 `README.md`，改用 `./ga` 命令。
4. 重新运行 `./ga gen-skills` 校验生成物。
5. 运行 `./ga check`、`./ga deploy --dry-run`、`./ga deploy ... apis`。
6. 运行 `./ga smoke researcher|weather|office-worker`，如实记录跳过层与未重启项。

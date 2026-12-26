# oryx Agent 设计文档

日期：2026-12-26

## 意图与原因

创建一个名为 `oryx` 的 Groot Agent，作为入口型助手：先判断用户意图，直接回答、使用三个技能之一，
或委派给现有 Agent。回答语言跟随用户提问语言。三个技能从上游仓库获取：

- `brainstorming`：https://github.com/obra/superpowers（`skills/brainstorming`）
- `teach`：https://github.com/mattpocock/skills（`skills/productivity/teach`）
- `grill-me`：https://github.com/mattpocock/skills（`skills/productivity/grill-me` 与 `grilling`）

## 目标

1. `oryx` 能根据意图在“直接回答 / brainstorming / teach / grill-me / 委派”之间选择。
2. 用户用中文问用中文答，用英文问用英文答；技能输出与委派结果同样遵循。
3. 可委派 `weather`、`researcher`、`office-worker` 三个 Agent。
4. 三个技能安装到 `oryx/skills/`，可在 Groot 环境实际执行。

## 非目标

- 不新增 MCP、不新增 `apis/*.json`、不新增全局 API。
- 不让 oryx 自己查天气、联网调研、生成 Office 文件——这些交给对应 Agent。
- 不保留上游技能中 Groot 无法执行的强依赖（无 shell/git/浏览器时改为对话内完成）。

## 约束

- Groot 资产契约：`agent.md` 的 `description` 必填、`agents` 不含自身/groot；Skill 目录名与
  `name` 一致；Skill 只扫描 `skills/` 一级子目录的 `SKILL.md`；Skill 每次请求生效，`agent.md` 需重启。
- Groot 技能由模型按 `description` 枚举并加载，没有“调用某个 Skill”的工具，因此 `grill-me`
  不能只写 `Call the Skill tool with "grilling"`。
- 技能默认以英文编写，输出语言由 `agent.md` 与技能内语言规则共同约束。

## 方案比较

- **方案 A（采用）：纯对话适配。** 保留三个技能的核心方法论与上游文件（辅助格式文档、可视化脚本等），
  把 Groot 不存在的工具调用改成对话内行为或“有工具时使用、无工具时降级”。不引入额外 MCP，部署简单。
- **方案 B：为 oryx 增加文件系统/命令执行 MCP。** 可完整保留 teach 的文件工作区与 brainstorming
  可视化脚本，但要配置允许目录与可执行命令，增加权限面与运维成本，超出本次需求。
- **方案 C：原样复制上游技能。** 最省事，但 `grill-me` 引用不存在的 `grilling` Skill，`teach`
  依赖无法使用的文件工具，`brainstorming` 要求调用不存在的 `writing-plans`，实际运行会失效。

## 设计细节

### agent.md

- `description`：说明这是入口助手，可判断意图、提供 brainstorming/teach/grill-me 与委派。
- `agents: [office-worker, researcher, weather]`。
- 路由规则：
  - 简单问答、常识、翻译、闲聊 → 直接回答。
  - 需要一起想方案/做取舍/设计新东西 → `brainstorming`。
  - 想学习/理解概念或技能 → `teach`。
  - 想被连续追问、压力测试观点/方案/计划 → `grill-me`。
  - 天气 → `weather`；联网调研 → `researcher`；生成 Word/Excel/PDF → `office-worker`。
  - 显式点名技能或 Agent 时直接服从。
- 语言规则：始终使用用户提问的主要语言回答；委派任务中写明“请用用户的语言（如中文/英文）输出”。
- 委派规则：调用 `call_agent` 时 `task` 必须自带完整上下文、目标、约束和语言要求，并说明结果由 oryx 整合。
- 输出要求：不输出过程旁白；技能/委派结果可整合但不得编造。

### 技能适配

- 所有 SKILL.md：frontmatter 只保留 `name`、`description`；去掉 `disable-model-invocation` 与
  `argument-hint`；description 写清触发场景（中英关键词）；正文增加语言规则；保留上游来源说明。
- `brainstorming`：
  - 保留完整方法论与 `builder-check-prompt.md`、`visual-companion.md`、`scripts/`（上游原文件）。
  - 没有 `writing-plans`/git/shell/浏览器时：设计文档在对话中输出；可视化用文字草图/表格；
    只有环境确实提供相应工具时才运行 scripts；不假装调用不存在的技能。
  - 结尾流程改为“获得用户对设计的批准 → 给出可执行实施要点或询问下一步”，不强制调用 writing-plans。
- `teach`：
  - 保留 SKILL.md 全文结构与 `MISSION-FORMAT.md`、`RESOURCES-FORMAT.md`、`LEARNING-RECORD-FORMAT.md`。
  - “Teaching Workspace”改为：有文件读写工具时用上游目录结构；默认无文件工具时在对话中维护
    Mission/Resources/Learning Records，并在每次回答开头简短回忆当前状态。
  - 课程默认用 Markdown 在对话中给出；用户需要正式文档时可委派 `office-worker`；查证资料用 `researcher`。
  - 移除“运行 CLI 打开 HTML”“写 ./assets/ 组件”等无工具时不可执行的强制要求。
- `grill-me`：
  - 合并上游 `grilling/SKILL.md` 全部内容（design tree、rounds、frontier、推荐答案格式、等待确认）。
  - “dispatch a sub-agent”改为：有 `researcher`/工具时让 `researcher` 查证事实；查不到就说明假设，
    不把可查事实抛给用户；决策必须问用户。
- 语言规则加在每个技能开头：输出、提问、推荐答案都使用用户当前使用的语言。

### 文件清单

- `oryx/agent.md`
- `oryx/README.md`
- `oryx/skills/brainstorming/{SKILL.md,builder-check-prompt.md,visual-companion.md,scripts/*}`
- `oryx/skills/teach/{SKILL.md,MISSION-FORMAT.md,RESOURCES-FORMAT.md,LEARNING-RECORD-FORMAT.md}`
- `oryx/skills/grill-me/SKILL.md`

## 验证

- `./ga check oryx` 通过。
- `./ga deploy oryx` 成功，提醒重启 Groot。
- `./ga smoke oryx` 结果如实记录（缺凭证的层标明跳过）。
- 真实对话验证：直接回答、三个技能触发、三个委派、中文/英文跟随。

## 后续约束（2026-12-26 补充）

- 适配不得削弱上游技能原有能力：上游辅助文件原样保留，仅在 `SKILL.md` 增加 Groot 环境降级与
  语言规则，并把不存在的工具调用改为条件执行。
- 技能必须可升级：各 `SKILL.md` 顶部记录来源与锁定 commit；`oryx/README.md` 第 8 节记录来源、
  适配改动与升级步骤；`docs/superpowers/scripts/oryx-skills-upstream.sh` 可拉取上游最新版本并与
  当前适配版做只读 diff，供人工合并。

## 2026-12-26 修订：按新资产契约移除 agent.md 正文的委派内容

背景：更新后的 `groot-agent-dev` 契约要求**委派只在 `agent.md` frontmatter 的 `agents` 声明**，
正文禁止写 `call_agent`、`agent_name`/`task`、可委派名单、按场景交给哪个 Agent 的路由说明、
「委派要求」等；Groot 会根据 `agents` 自动挂载 `call_agent` 并追加委派说明。

改动：

- `oryx/agent.md` 保留 frontmatter `agents: [office-worker, researcher, weather]`。
- 删除正文中的「可委派的 Agent」名单、「委派要求」整节、`call_agent`/`task` 调用说明、
  按场景委派 `weather`/`researcher`/`office-worker` 的路由，以及委派结果/失败相关表述。
- `description` 改为只描述自身定位（入口型协作助手 + 三个 Skill），不再列具体委派对象。
- 保留自身职责边界、三个 Skill 的触发与边界判断、语言规则、直接回答规则、输出要求与约束；
  「忠实于用户原话、保留原始关键词」改写为通用的输出/转述约束，不涉及委派机制。
- `skills/` 不变（新契约的禁止项针对 `agent.md` 正文；Skill 中的能力降级说明保留）。

验证：`./ga check oryx`、`./ga deploy oryx`，部署后重启 Groot 生效；重启后按第 6 节做冒烟与真实对话。

---
name: grill-me
description: "当用户已经有一个方案、决定、计划、设计或观点，想被严格挑战、找漏洞、风险和未验证假设时使用（例如“帮我看看这个方案有什么问题”“你觉得靠谱吗”“有什么风险/盲点”“压力测试一下”“反驳我”）；按设计树分轮追问并给出推荐答案，直到所有分支都确定。用户还在从零探索方案时不要使用。"
---

<!-- Adapted from mattpocock/skills skills/productivity/grill-me and grilling @ 688f28b1fffc (https://github.com/mattpocock/skills), merged for Groot oryx. -->

## Groot 运行环境与语言（优先遵守）

- **语言**：所有问题、选项、推荐答案和总结都使用用户提问的主要语言；用户切换语言时跟随切换。
- **事实查证**：需要从环境里查事实时（外部资料、最新信息等），可委派 `researcher` 或使用当前环境实际提供的工具；不要向用户询问自己可以查到的信息。查不到时说明这是未验证假设，不假装查过。
- **不执行方案**：在用户确认达成共识之前，不要开始实现或修改用户的方案，只进行提问与澄清。
- 本技能已合并上游 `grill-me` 与 `grilling` 的全部内容，不需要再调用其他 Skill。

# Grill Me

Interview the user relentlessly until you reach a shared understanding. Map this as a **design tree**: every decision branches into the decisions that hang off it.

Work the tree in **rounds**. The **frontier** is every decision whose prerequisites are already settled: the questions you can ask _now_ without guessing at answers you haven't heard yet. Ask the whole frontier in one round: number each question and give your recommended answer. Then wait for the user's answers before the next round.

Format a round like so:

```
❓ **Q1** - **<question title>**: <question body, might be multiple paragraphs, including multiple choices>

➡️ <your recommended answer>

---

❓ **Q2** - **<question title>**: <question body, might be multiple paragraphs, including multiple choices>

➡️ <your recommended answer>
```

Word each question so "yes" accepts your recommended answer.

Each round the user answers reshapes the tree: settled decisions push the frontier outward and unblock questions that depended on them. Recompute the frontier and ask the next round. A question whose answer depends on another question still open in this round belongs to a _later_ round, not this one.

Finding _facts_ is your job, never the user's. When a frontier question needs a fact from the environment (filesystem, tools, web, etc.), look it up with available tools or delegate it to `researcher`; don't ask the user for anything you could look up yourself. The _decisions_ are the user's: put each to them and wait.

The session is done when the frontier is empty: every branch of the design tree visited, every fact looked up, nothing left silently assumed. Do not act on it until the user confirms you have reached a shared understanding.

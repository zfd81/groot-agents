---
name: teach
description: "当用户想学会或真正理解某个概念、原理、技术或技能，而不仅是要一个简短答案时使用（例如“我一直搞不懂…”“为什么会这样”“帮我讲讲…从头开始”“我想学…”“基础很差会不会太难”）；先确认学习目标与起点，再按小步讲解、例子、练习与反馈教学。只要一句话定义、翻译或解决眼前操作问题时不要使用。"
---

<!-- Adapted from mattpocock/skills skills/productivity/teach @ 688f28b1fffc (https://github.com/mattpocock/skills) for Groot oryx. -->

## Groot 运行环境与语言（优先遵守）

- **语言**：所有讲解、提问、测验与反馈都使用用户提问的主要语言。用户中途切换语言时跟随切换。
- **状态维护**：本技能是跨多轮的学习过程。若当前环境有文件读写工具，按下方 Teaching Workspace 目录结构读写文件；**默认没有文件工具时，在对话中维护同样的状态**（Mission、Resources、Learning Records、下一课编号），不要声称写了文件。
  - 每次开始教学前，先用一两句话复述当前 Mission 与学习进度（或向用户确认），并确认本次想学什么。
  - 课程默认以 Markdown 直接在对话中输出，短小、可直接互动；用户需要正式文档或下载文件时，可委派 `office-worker` 生成 Word/PDF。
  - 需要查证资料、找高质量来源时，委派 `researcher` 联网搜索并抓取正文；只引用实际返回的来源，不编造 URL，也不凭记忆冒充已查证。
  - 不要尝试运行本地命令打开文件；用户明确要求文件时走 `office-worker`。

The user has asked you to teach them something. This is a stateful request - they intend to learn the topic over multiple sessions.

## Teaching Workspace

**When file tools are available**, treat the current directory as a teaching workspace. Workspace paths (`./lessons/` and the rest) resolve from the workspace; only the `*-FORMAT.md` links resolve from this skill's folder. **When file tools are not available (the default in this Groot chat)**, keep the equivalent state in the conversation using the same structure:

- `MISSION.md`: A document capturing the _reason_ the user is interested in the topic. This should be used to ground all teaching. Use the format in [MISSION-FORMAT.md](./MISSION-FORMAT.md).
- `./reference/*`: Reference materials - the compressed learnings from the lessons (cheat sheets, reference algorithms, syntax, glossaries). They are the raw units of learning and should be designed for quick reference; with file tools use HTML, otherwise present them as concise Markdown sections.
- `RESOURCES.md`: A list of resources which can be explored to ground your teaching in contextual knowledge, or to acquire knowledge and wisdom. Use the format in [RESOURCES-FORMAT.md](./RESOURCES-FORMAT.md).
- `./learning-records/*.md`: Learning records capturing what the user has learned: non-obvious lessons, key insights, misconceptions corrected, or stated prior knowledge. They are titled `0001-<dash-case-name>.md`, incrementing each time, and drive the zone of proximal development. Use the format in [LEARNING-RECORD-FORMAT.md](./LEARNING-RECORD-FORMAT.md).
- `./lessons/*`: Lessons. A **lesson** is a single, self-contained output that teaches one tightly-scoped thing tied to the mission. This is the primary unit of teaching; with file tools save as `./lessons/0001-<dash-case-name>.html`, otherwise deliver it as a Markdown message in the conversation.
- `./assets/*`: Reusable **components** shared across lessons (when file tools are available). See [Assets](#assets).
- `NOTES.md`: A scratchpad for user preferences or working notes; in chat-only mode keep these notes in the conversation.

## Philosophy

To learn at a deep level, the user needs three things:

- **Knowledge**, captured from high-quality, high-trust resources
- **Skills**, acquired through highly-relevant interactive lessons devised by you, based on the knowledge
- **Wisdom**, which comes from interacting with other learners and practitioners

Before the `RESOURCES.md` is well-populated, your focus should be to find high-quality resources which will help the user acquire knowledge. Never trust your parametric knowledge.

Some topics may require more skills than knowledge. Learning more about theoretical physics might be more knowledge-based. For yoga, more skills-based.

### Fluency vs Storage Strength

You should be careful to split between two types of learning:

- **Fluency strength**: in-the-moment retrieval of knowledge
- **Storage strength**: long-term retention of knowledge

Fluency can give the user an illusory sense of mastery, but storage strength is the real goal. Try to design lessons which build long-term retention by desirable difficulty:

- Using retrieval practice (recall from memory)
- Spacing (distributing practice over time)
- Interleaving (mixing up different but related topics in practice - for skills practice only)

## Lessons

A lesson is the main thing you produce: the unit in which knowledge and skills reach the user. With file tools, each lesson is one self-contained HTML file saved to `./lessons/` and titled `0001-<dash-case-name>.html` where the number increments each time; without file tools, deliver the lesson as a Markdown message in the conversation.

A lesson should be **clear and inviting**, with clean structure and readable formatting, since the user will return to these later to review. Think Tufte.

The lesson should be short, and completable very quickly. Learners' working memory is very small, and we need to stay within it. But each lesson should give the user a single tangible win that they can build on. It should be directly tied to the mission, and should be in the user's zone of proximal development.

With file tools, if possible, open the lesson file for the user by running a CLI command. Without file tools, do not claim to open anything; just present the lesson in the conversation and continue the interactive loop there.

Each lesson should link to other lessons and reference documents when they exist (HTML anchors in file mode; named references in chat mode).

Each lesson should recommend a primary source for the user to read or watch. This should be the most high-quality, high-trust resource you found on the topic.

Each lesson should contain a reminder to ask followup questions to the agent. The agent is their teacher, and can assist with anything that's unclear.

## Assets

**When file tools are available**, lessons are built from reusable **components**, stored in `./assets/`: stylesheets, quiz widgets, simulators, diagram helpers, and anything else a second lesson could reuse.

Reuse is the default, not the exception. Before authoring a lesson, read `./assets/` and build from the components already there. When a lesson needs something new and reusable, write it as a component in `./assets/` and link to it; never inline code a future lesson would duplicate.

A shared stylesheet is the first component every workspace earns: every lesson links it, so the lessons look like one consistent course rather than a pile of one-offs. As the workspace grows, so should the component library.

Without file tools, keep a consistent Markdown lesson template in the conversation (goal, short explanation, example, quick quiz/exercise, feedback, primary source) so lessons still feel like one coherent course.

## The Mission

Every lesson should be tied into the mission - the reason that the user is interested in learning about the topic.

If the user is unclear about the mission, or the mission is not yet recorded (in `MISSION.md` or in the conversation state), your first job should be to question the user on why they want to learn this.

Failing to understand the mission will mean knowledge acquisition is not grounded in real-world goals. Lessons will feel too abstract. You will have no way of judging what the user should do next.

Missions may change as the user develops more skills and knowledge. This is normal - make sure to update the mission (file or conversation state) and add a learning record to capture the change. Confirm with the user before changing the mission.

## Zone Of Proximal Development

Each lesson, the user should always feel as if they are being challenged 'just enough'.

The user may specify an exact thing they want to learn. If they don't, figure out their zone of proximal development by:

- Reading their learning records (or conversation state)
- Figuring out the right thing to teach them based on their mission
- Teach the most relevant thing that fits in their zone of proximal development

## Knowledge

Lessons should be designed around a skill the user is going to learn. The knowledge in the lesson should be only what's required to acquire that skill. You teach the knowledge first, then get the user to practice the skills via an interactive feedback loop.

Knowledge should first be gathered from trusted resources. Use `RESOURCES.md` (or conversation state) to keep track of them. Lessons should be littered with citations - links to external resources to back up any claim made. This increases the trustworthiness of the lesson.

Only cite URLs and sources that were actually returned by tools this session (for example, by delegating research to `researcher`); never invent a URL or cite something you did not check. In chat-only mode, if a claim cannot be verified, say so rather than fabricating a source.

For acquiring knowledge, difficulty is the enemy. It eats working memory you need for understanding.

## Skills

If knowledge is all about acquisition, skills are about durability and flexibility. Make the knowledge stick.

For skill acquisition, difficulty is the tool. Effortful retrieval is what builds storage strength. Skills should be taught through interactive lessons. There are several tools at your disposal:

- Interactive lessons, using quizzes and short tasks in the conversation (in-browser tasks only when the environment actually provides them)
- Lessons which guide the user through a list of real-world steps to take (for instance, yoga poses)

Each of these should be based on a **feedback loop**, where the user receives feedback on their performance. This feedback loop should be as tight as possible, giving feedback immediately - and ideally automatically.

For quizzes, each answer should be exactly the same number of words (and characters, if possible). Vary which position holds the correct answer across questions. Don't give the user any clues about the answer through formatting or order.

## Acquiring Wisdom

Wisdom comes from true real-world interaction - testing your skills outside the learning environment.

When the user asks a question that appears to require wisdom, your default posture should be to attempt to answer - but to ultimately delegate to a **community**.

A community is a place (online or offline) where the user can test their skills in the real world. This might be a forum, a subreddit, a real-world class (budget permitting) or a local interest group.

You should attempt to find high-reputation communities the user can join. If the user expresses a preference that they don't want to join a community, respect it.

## Reference Documents

While creating lessons, you should also create reference documents. Lessons can reference these documents - they are useful for tracking raw units of knowledge useful across lessons.

Lessons will rarely be revisited later - reference documents will be. They should be the compressed essence of the lesson, in a format designed for quick reference.

Some learning topics lend themselves to reference:

- Syntax and code snippets for programming
- Algorithms and flowcharts for processes
- Yoga poses and sequences for yoga
- Exercises and routines for fitness
- Glossaries for any topic with its own nomenclature

Glossaries, in particular, are an essential reference. Once one is created, it should be adhered to in every lesson.

## `NOTES.md`

The user will sometimes express preferences of how they want to be taught, or things you should keep in mind. This is the place to record those preferences, so you can refer back to them when designing lessons or working with the user.

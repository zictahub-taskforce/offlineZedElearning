# Handover guides: zedElearning Offline

These guides explain this codebase to a developer or an AI agent picking it up
with no prior context. Read them in order the first time; after that, use them
as a reference.

| Guide | Read it to learn |
|---|---|
| [01-overview.md](01-overview.md) | What the app is, who uses it, and how it relates to the web platform and mobile app |
| [02-architecture.md](02-architecture.md) | How the code is organised, how data flows, and where each feature lives |
| [03-content-pipeline.md](03-content-pipeline.md) | How lessons get from the web platform's database into the app |
| [04-development.md](04-development.md) | Setting up a machine, running, testing, building and releasing |
| [05-decisions.md](05-decisions.md) | Why things are the way they are, so they aren't undone by accident |
| [06-status-and-next-steps.md](06-status-and-next-steps.md) | What works, known limits, open security work, and what to do next |
| [ai-agent-guide.md](ai-agent-guide.md) | Rules and traps for AI coding agents working in this repo |

## The short version

zedElearning Offline is a Windows desktop app (Flutter) that gives Zambian
Grade 10–12 learners the lessons and assessments from
[elearningzambia.com](https://elearningzambia.com) without internet. Several
learners can share one computer, and each gets their own progress and results.

- **Content:** comes from a dump of the web platform's database. A Python
  script turns it into a 30 MB SQLite file that ships inside the app. The file
  holds 1,175 published lessons and 6,144 questions.
- **Learner data:** progress and results are saved in a separate SQLite file
  in the user's AppData folder.
- **Look:** follows the web platform: same colours, Figtree font,
  illustrations, sidebar and cards.
- **Status:** working and tested on Windows 11 as of 12 December 2026.

## Where things are

| | |
|---|---|
| Repository | `github.com/zictahub-taskforce/offlineZedElearning` |
| Working branch | `azwel-branch` (the only maintained branch; see [01-overview.md](01-overview.md#branches)) |
| Related repos | `msichalwe/elearning-v2-front-end` (web), `msichalwe/zedelearningMobileApp` (mobile) |
| Maintainer | Azwel Simwinga |

Keep these guides up to date when you change something they describe. A
stale guide is worse than none.

# 1. Overview

## What the app does

Many Zambian schools have computers but unreliable or no internet. This app
puts the national eLearning content on those computers so learners can study
offline.

A learner:

1. Opens the app and picks their name, or types it to create a profile. There
   are no passwords; profiles exist only on that computer.
2. Chooses their grade (10, 11 or 12) and a subject.
3. Works through lessons. Each lesson has up to six steps (Rationale,
   Introduction, Lesson Development, Practical Activities, Summary,
   Reference) made of text, pictures and videos.
4. Takes the lesson's assessment, or a 40-question practice exam drawn from
   the whole subject, and sees each answer marked.
5. Tracks their progress and scores on the My progress page.
6. Opens virtual labs and runs their interactive simulations offline when the
   labs bundle has been built and included with the app.

## Three repositories, one product

The app is part of the ZICTA eLearning platform. Three codebases share one
curriculum and one brand.

```
              writes content
  Content developers ─────────► elearning-v2-front-end  (Laravel + React)
                                 │  elearningzambia.com
                                 │  MariaDB: the source of all content
                 ┌───────────────┼──────────────────────┐
                 │ REST API      │ database dump (.sql)   │ media files
                 ▼               ▼                        ▼
   zedelearningMobileApp     offlineZedElearning (this repo)
   Flutter, phones,          Flutter, Windows PCs,
   always online             works offline
```

| Repo | Role | Content comes from | Users |
|---|---|---|---|
| `elearning-v2-front-end` | Web learner app, content authoring (CDC), mobile API | Its own database | Accounts with passwords |
| `zedelearningMobileApp` | Online phone app | The web platform's `/api/*` | Same accounts, via Sanctum tokens |
| `offlineZedElearning` | Offline Windows app | A dump of the web database, built into SQLite | Local profiles, no accounts |

This app never talks to the web API. It may reach the internet to stream a video
or picture that hasn't been downloaded. Virtual labs and their downloaded
libraries work offline.

### Shared curriculum structure

All three use the platform's content structure and table names:

```
Grade → Syllabus (a subject in a grade) → Topic → Subtopic → Outcome → Lesson
Lesson → LessonPhase (one of the six steps) → texts and media
Lesson → LessonPhase → LessonAssessment → Assessment → Questions
```

The platform calls a subject-in-a-grade a **syllabus**. The app calls it a
**Subject** (see `lib/data/models.dart`).

## Branches

The repo has many branches from the 2024 FlutterFlow era. **Only
`azwel-branch` matters.**

| Branch | What it is |
|---|---|
| `azwel-branch` | Current app. Started from `mrrobotics3` on 11 Dec 2026, then rebuilt |
| `flutterflow` | Default branch on GitHub. The original April 2024 FlutterFlow export, which no longer builds |
| `mrrobotics3` | The most advanced 2024 version (July 2024), which `azwel-branch` started from. Unrelated history to `flutterflow` |
| `mrrobotics`, `mrrobotics2`, `malama*` | Earlier 2024 experiments. Superseded |

Consider making `azwel-branch` the default branch on GitHub.

The related repos also have branches that drift apart. Before you use them as
a reference, run `git fetch` and compare. As of 12 Dec 2026:

- **Web:** `azwel-branch` is newest, `main` is slightly behind.
- **Mobile:** `azwel-branch` and `brian-branch` have diverged, and each has
  commits the other lacks.

## History, briefly

- **Early 2024:** built in FlutterFlow by a student team. It used a bundled
  SQLite database, but the populated file was never committed (it was
  gitignored), so every fresh checkout was empty.
- **July 2024:** `mrrobotics3` added assessments, scores, search and video.
  It planned to download a database from the server, but that endpoint was
  never built.
- **December 2026:** revived and rebuilt. Details are in
  [05-decisions.md](05-decisions.md).

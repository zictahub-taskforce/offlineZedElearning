# zedElearning Offline

A Windows app that gives Grade 10–12 learners the [elearningzambia.com](https://elearningzambia.com)
lessons and assessments without internet. Several learners can share one computer;
each has their own progress and results.

**Just want it running, or need to build the installer?** Follow [GETTING-STARTED.md](GETTING-STARTED.md).

**New to this codebase?** Start with the handover guides in [.docs/](.docs/README.md).
They cover the whole picture for developers and AI agents.

**Need to run the Windows app or build an installer for the team?** Follow the
[Windows setup, run and installer guide](.docs/04-development.md).

It is the offline companion to two other projects:

- **elearning-v2-front-end** (Laravel): where content is written. The source of everything here.
- **zedelearningMobileApp** (Flutter): the online phone app.

## Set up

You need Flutter (stable), Visual Studio Build Tools with *Desktop development with C++*,
Windows Developer Mode turned on, and Python 3.

The content is not in git. Build it from a phpMyAdmin export of the platform's database:

```
pip install beautifulsoup4
python tool/build_offline_db.py path/to/elearning.sql
python tool/download_media.py              # pictures
python tool/download_media.py --videos     # pictures and videos, several GB
python tool/build_labs.py path/to/elearning-v2-front-end  # optional virtual labs
flutter run -d windows
```

`build_offline_db.py` exports published lessons only. It never copies user accounts,
answers or progress. Never ship a raw database export: it contains real people's data.

The content builders can be run again at any time to pick up new content. Media without a
downloaded copy is streamed when there is internet.

The lab builder copies the simulations listed by the web platform and saves
their libraries for offline use. It needs the web repository and internet access
to download those libraries the first time. Its `offline_labs/` output is
gitignored and included in Windows release builds when present.

The app also has an **Update lessons** page and a **Build installer EXE** button
when it is running from this developer checkout. These use the live offline
content API described in [.docs/03-content-pipeline.md](.docs/03-content-pipeline.md).
The web API endpoint must be deployed before these actions can download current
content. Its website address is configurable under **Settings > Website address**
and defaults to `https://elearningzambia.com`.

## Release

`flutter build windows --release` creates a portable Release folder from the
content already present in the checkout. For a shareable setup EXE that first
downloads and bundles the latest live lessons, media and labs, use **Settings >
Build installer EXE** or follow the installer steps in the
[Windows setup, run and installer guide](.docs/04-development.md).

```
flutter build windows --release
```

Ship the whole `build/windows/x64/runner/Release` folder. It includes the content and
copies of `offline_media/` and `offline_labs/` when those folders exist.

## How it fits together

| Path | What it does |
|---|---|
| `lib/data/content_repository.dart` | Reads lessons and questions (read-only) |
| `lib/data/learner_store.dart` | Saves progress and results, in a separate database |
| `lib/data/question_marking.dart` | Marks answers by the same rules as the web and mobile apps |
| `lib/data/local_media.dart` | Finds downloaded pictures and videos |
| `lib/state/session.dart` | The current learner, grade and progress |
| `lib/screens/`, `lib/widgets/` | The interface |
| `tool/clean_html.py` | Tidies lesson HTML pasted from Word |

Learner data is kept in `%APPDATA%\ZICTA\zedElearning Offline`, so updating the app keeps it.

## Tests

`flutter test` needs the content database. It checks the content, the marking, and walks
through the app as a learner. To open every phase of every lesson, set `ZED_LESSON_STEP=1`.

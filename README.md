# zedElearning Offline

A Windows app that gives Grade 10–12 learners the [elearningzambia.com](https://elearningzambia.com)
lessons and assessments without internet. Several learners can share one computer;
each has their own progress and results.

**New to this codebase?** Start with the handover guides in [.docs/](.docs/README.md).
They cover the whole picture for developers and AI agents.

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
flutter run -d windows
```

`build_offline_db.py` exports published lessons only. It never copies user accounts,
answers or progress. Never ship a raw database export: it contains real people's data.

Both scripts can be run again at any time to pick up new content. Media without a
downloaded copy is streamed when there is internet.

## Release

```
flutter build windows --release
```

Ship the whole `build/windows/x64/runner/Release` folder. It includes the content and
whatever is in `offline_media/`.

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

# Guide for AI coding agents

Read [README.md](README.md) and [02-architecture.md](02-architecture.md)
first. This page adds the rules and traps that matter most when an agent
changes this repo.

## Hard rules

1. **Never commit, ship or paste content from a database export (`*.sql`).**
   It contains about 20,000 real people's personal data. Only
   `tool/build_offline_db.py` may read it, and only its content tables.
2. **Never commit `assets/sqlite_db_files/` or `offline_media/`.** They are
   built artefacts and gitignored on purpose.
3. **Don't override authored lesson styling** (colours, sizes) to "fix"
   readability. Change `tool/clean_html.py` or the renderer instead; see
   [05-decisions.md](05-decisions.md).
4. **Don't change the marking rules on your own.** They must match the web
   and mobile apps. If you change them, change them in all three.
5. **Don't change `Runner.rc` company or product names** without moving
   learner data. It would orphan every learner's progress.
6. **Work on `azwel-branch`.** The other branches are history.
7. **Build virtual labs from the intended web release.** `tool/build_labs.py`
   reads a local Laravel checkout; it does not fetch or verify the production
   version. Use a source snapshot matching the deployed release when preparing
   an offline bundle.

## Before you finish any change

```
flutter analyze     # must say: No issues found!
flutter test        # all must pass; needs the content database
```

- **After changing `ContentHtml`, `clean_html.py` or the lesson screen:**
  also run the every-lesson check (`ZED_LESSON_STEP=1`), described in
  [04-development.md](04-development.md#tests).
- **After a design change:** run with `ZED_SHOTS=<folder>` and look at the
  screenshots.
- **After changing dependencies:** run `flutter build windows`, because
  `flutter analyze` misses package compile errors.

## Where to make common changes

| Task | Edit |
|---|---|
| New page | `lib/screens/`, then add a route in `lib/router.dart` |
| New query | `lib/data/content_repository.dart`, always with `?` parameters |
| Save something new for a learner | `lib/data/learner_store.dart` (raise the database version and add a migration), then `lib/state/session.dart` |
| Colours, fonts, subject icons | `lib/theme.dart` |
| Shared cards, empty states, grids | `lib/widgets/common.dart` |
| How lesson HTML looks | `lib/widgets/content_html.dart` for display, `tool/clean_html.py` for the content itself |
| Support a new question type | `lib/widgets/question_input.dart`, `lib/data/question_marking.dart`, the type aliases in `tool/build_offline_db.py`, and tests |
| What ships in the content | `tool/build_offline_db.py` (`CONTENT_TABLES`, `PRUNE`, `NORMALISE`) and `tool/offline_schema.sql` |

## Traps found the hard way

- **`html` is pinned below 0.15.7.** Newer versions break `flutter_html`
  3.0.0 at compile time.
- **The Windows CMake file has a native-assets block.** Without it
  `sqlite3.dll` isn't copied and the app fails at startup. Don't delete it
  when regenerating `windows/`.
- **Identify a learner only by `Profile.id`**, which is their creation time
  in milliseconds. Never use `hashCode` or the name; using `hashCode` is what
  broke progress in 2024.
- **Exams load questions once.** Never put a query inside `build()` or a
  `FutureBuilder` that rebuilds, or random questions will swap mid-exam.
- **`ContentHtml` inside a tappable option is wrapped in `IgnorePointer`.**
  `flutter_html` would otherwise swallow the tap.
- **Tests use real content and an in-memory learner database.** To test a
  feature that needs data, sign in a profile first (`signIn` in
  `app_test.dart`), not through private state.
- **Tables can't be nested.** `flutter_html_table` can't lay them out, so the
  cleaner flattens inner tables. Keep it that way.

## Related repos, if a task crosses into them

- **Web (`elearning-v2-front-end`):** Laravel 12, React and Inertia. Its own
  `CLAUDE.md` and `README.md` explain it. The mobile API is
  `app/Http/Controllers/FlutterApiController.php` with routes in
  `routes/api.php`. Fetch and check the newest branch first.
- **Mobile (`zedelearningMobileApp`):** Flutter, partly FlutterFlow. It talks
  only to the web API. Its branches have diverged (see
  [01-overview.md](01-overview.md#branches)).

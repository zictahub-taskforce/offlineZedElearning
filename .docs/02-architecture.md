# 2. Architecture

## Layers

```
lib/
├── main.dart              Starts the window, opens both databases, runs the app
├── router.dart            Every screen and its URL (go_router)
├── theme.dart             Colours (Brand), Material theme, subject icons and colours
├── app_constants.dart     Where media is served from online
├── data/                  No Flutter widgets here
│   ├── models.dart            Plain data classes
│   ├── content_repository.dart  Read-only queries on the bundled content
│   ├── learner_store.dart     Progress and results, read and write
│   ├── question_marking.dart  Marking rules
│   ├── local_media.dart       Finds downloaded pictures and videos
│   └── labs.dart              Lab catalogue and loopback file server
├── state/
│   └── session.dart       The learner, grade, progress and results (ChangeNotifier)
├── screens/               One file per page
└── widgets/               Shared pieces: app shell, cards, HTML, video, answers
```

Dependencies only point downwards: screens → state → data. Nothing in
`data/` imports Flutter UI.

## Two databases

| | Content | Learner data |
|---|---|---|
| File | `assets/sqlite_db_files/sqlLiteElearning.db` | `%APPDATA%\ZICTA\zedElearning Offline\learners.db` |
| Made by | `tool/build_offline_db.py` | The app, on first run |
| Opened | Read-only | Read and write |
| Code | `ContentRepository` | `LearnerStore` |
| In git? | No (gitignored, about 30 MB) | No (it's on each user's computer) |

They are kept apart on purpose. Updating the content means replacing one file,
and it can never wipe a learner's progress.

**Where the content is opened from:** on Windows, Flutter assets are ordinary
files, so `main.dart` opens the database where it was installed
(`<exe folder>\data\flutter_assets\assets\sqlite_db_files\`). Nothing is
copied, so it can't go stale. On other platforms it is copied to the support
folder and re-copied when its size changes.

**Learner tables** (created in `LearnerStore.open`):

- `lesson_progress(profile_id, lesson_id, lesson_phase_id, progress, updated_at)`:
  one row per learner per lesson. `progress` is the furthest percentage
  reached, which only goes up. `lesson_phase_id` is where to resume.
- `attempts(id, profile_id, assessment_id, syllabus_id, title, earned, out_of, answers, taken_at)`:
  one row per finished assessment or exam. `assessment_id` is null for a
  practice exam, which uses `syllabus_id` instead. `answers` is JSON: each
  question with the learner's answer, the correct answer and marks, as HTML.

Column names match the web platform's, so syncing results back to it later
is straightforward.

**Profiles** are stored in `shared_preferences.json` in the same folder,
under the key `flutter.ff_users`. That name is kept from the 2024 version. A
profile's id is its creation time in milliseconds, and `profile_id` refers to
it. The chosen grade is stored per profile as `grade_<profile id>`.

## Startup

`main.dart`:

1. Opens the window: maximised, with a minimum size of 760×560 so it fits a
   1366×768 laptop.
2. Starts SQLite over FFI. The standard `sqflite` package has no Windows
   support.
3. Starts `LocalMedia`, which looks for downloaded media.
4. Opens the content and learner databases.
5. Loads the `Session`: profiles and the subject list.
6. Loads the optional virtual-labs catalogue from `<exe folder>\labs` or the
   app-support `labs` folder. On Windows it initializes WebView2's writable
   user-data folder under app support.
7. If startup fails, it shows an error screen instead of a blank window.

## Navigation

`router.dart` defines every page. Screens move between pages with
`context.go('/path')`. Opening any page except `/` without a signed-in
profile sends the learner back to `/`.

| Path | Screen | Shell? |
|---|---|---|
| `/` | `ProfilesScreen`: choose or create a learner | No |
| `/home` | `HomeScreen`: greeting, stats, carry on, subjects | Yes |
| `/subject/:syllabusId` | `SubjectScreen`: topics and lessons | Yes |
| `/lesson/:lessonId` | `LessonScreen`: the lesson's steps | Yes |
| `/assessment/:assessmentId` | `AssessmentScreen.assessment` | No (full screen) |
| `/exam/:syllabusId` | `AssessmentScreen.exam`: 40 random questions | No |
| `/results/:attemptId` | `ResultsScreen`: score and every answer | Yes |
| `/progress` | `ProgressScreen` | Yes |
| `/search` | `SearchScreen` | Yes |
| `/labs` | `LabsScreen` | Yes |
| `/lab/:id` | `LabScreen` | Yes |

The **shell** (`widgets/app_shell.dart`) is the sidebar, with grade picker,
subjects and lesson-count badges, plus the top bar with search and the
current learner. Below 1080 px wide the sidebar becomes a drawer.
Assessments have no shell, so nothing distracts from them, and they ask
before you leave mid-way.

## State

`Session` (`state/session.dart`) is the single `ChangeNotifier`, provided at
the top of the app. It holds:

- every `Subject`, with its lesson ids and assessment count, loaded once at
  startup;
- the profiles, the signed-in profile and their grade;
- the signed-in learner's progress (`Map<lessonId, LessonProgress>`) and
  attempts, loaded on sign-in and kept in memory.

Screens call `context.watch<Session>()` to redraw when it changes, and
`Session` methods to change it: `reachPhase`, `saveAttempt`, `setGrade` and
so on. Content that is only needed on one screen (a lesson, a topic outline)
is loaded there through `AsyncView`, not kept in `Session`.

## Features in detail

### Lessons (`screens/lesson_screen.dart`)

- `ContentRepository.lesson(id)` gathers the lesson's phases in platform
  order (`lesson_phase_type_id`). Each phase holds its text blocks, then its
  media blocks. Empty phases are left out.
- A media block can have text around it. `text_position` (top, bottom, left
  or right) decides where, and left or right fall back to stacked on narrow
  windows. This matches the web's `LessonMedia.jsx`.
- Opening a step calls `Session.reachPhase`, which saves progress. An
  unfinished lesson reopens at the step last viewed.
- The last step offers the lesson's assessment and the next lesson in
  teaching order.

### Authored HTML (`widgets/content_html.dart`)

Lesson text is HTML written in the web platform's editor, mostly pasted from
Word. `ContentHtml` renders it with `flutter_html` and adds:

- `<img>`: `MediaImage` uses the downloaded copy if there is one, otherwise
  the web. Click to enlarge. Embedded `data:` pictures work too.
- `<video>`: `MediaVideo` (see below).
- tables: via `flutter_html_table`. Column widths are worked out in advance
  by the content pipeline.
- link clicks open in the browser, for http and https only.

The authors' own colours, sizes and emphasis are kept on purpose. The web
team decided content must look the way the author made it.

### Video (`widgets/media_video.dart`)

Nothing loads until the learner presses play, because a lesson can contain
many videos. The downloaded copy plays if there is one; otherwise the video
streams, and if that fails too, a clear message says so. The Windows backend
is `video_player_win`, and `chewie` provides the controls.

### Assessments (`screens/assessment_screen.dart`, `widgets/question_input.dart`, `data/question_marking.dart`)

Question types and what an answer looks like in code:

| Type | Control | Answer value | Marks |
|---|---|---|---|
| `multiplechoice` | Option cards | the chosen option's HTML (`String`) | 1 |
| `trueorfalse` | True / False cards | `'True'` or `'False'` | 1 |
| `shortanswer` | Text field | typed text | 1 |
| `checklist` | Tick boxes | `Set<String>` of chosen options | 1 per correct option chosen |
| `fillintheblanksnew` | Fields inside the sentence | `Map<wordId, String>` | 1 per blank |

The marking rules are the same as on the web and mobile apps:

- Answers are compared as plain text, ignoring HTML, case and extra spaces.
  Superscripts count as ordinary digits, so ² equals 2.
- Options that are only pictures are compared by the picture's address.
- If a stored multiple-choice answer has lost its letter ("CPU" instead of
  "D. CPU"), it is matched to the right option.
- A blank accepts its word without trailing punctuation, so "water" counts
  for "water.".
- About 74 questions were published without an answer. They are shown but
  not counted.

`review()` builds the record for the results page, escaping anything the
learner typed. Questions load once per sitting. This matters for exams,
which use `ORDER BY random()`: re-querying would swap the questions under
the learner's answers, as the 2024 version did.

### Search (`ContentRepository.search`)

Every word typed must appear in the lesson, topic or subtopic name. Matches
on the lesson name come first, then the learner's own grade. Queries use
parameters, so quotes and `%` are safe.

### Virtual labs (`data/labs.dart`, `screens/labs_screen.dart`, `screens/lab_screen.dart`)

The lab catalogue is `labs/labs.json` in the app-support folder (from an update)
or beside the executable (from the installer); the first one found wins. It
comes in the live package, which the web platform builds from its own lab pages
(see [03-content-pipeline.md](03-content-pipeline.md#virtual-labs)). With no
catalogue, the sidebar hides the labs entry.

The app serves a selected lab and its sibling resources from an ephemeral HTTP
server bound only to `127.0.0.1`; browser pages commonly fail to load sibling
files from `file://` URLs. The embedded Windows WebView2 runtime loads that
local address. The catalogue's integer route parameter is its current list
position, so rebuild and ship the catalogue and files together.

### Content updates (`data/content_updates.dart`, `state/update_checker.dart`, `screens/content_update_screen.dart`)

- **Checking.** `UpdateChecker` asks the website for its manifest 20 seconds
  after the app opens, then every hour. When the website's version differs from
  the content in use, the shell shows a banner with **Download update**. Without
  internet it stays silent. Closing the banner hides it until something new
  turns up.
- **What is installed.** `installedContent()` is the last downloaded update's
  `content-manifest.json` in app-support, or else the one the installer put
  beside the executable. `preferNewInstallerContent()` runs at startup: if a
  newer installer has been installed over downloaded content, the installer's
  content wins (downloaded media stays cached).
- **Downloading.** `ContentUpdateService.download` fetches only files whose
  path, size and SHA-256 don't match something already on the computer: in
  app-support, beside the executable, or staged by an earlier attempt. Several
  files download at once; each resumes with a byte range after a dropped
  connection and retries on its own; **Pause** keeps everything received.
  Partial files are named by fingerprint, so pieces of two versions never mix.
  Everything is staged in `pending-content-update/` and checked before use.
- **The download belongs to the app, not the page.** `UpdateChecker` owns the
  download, so the learner can leave the Update page and carry on studying; the
  banner on every page shows the percentage, and the Update page shows the same
  progress when reopened. Progress starts from the bytes already on disk, so a
  resumed download never counts up from zero. A persisted flag
  (`content_download_wanted`) makes an interrupted download carry on by itself
  the next time the app opens; **Pause** clears it, so a paused download stays
  paused until **Continue**. Started without internet, it waits and retries.
- **Installing.** `activatePendingContentUpdate()` runs at startup, before the
  database opens. It moves the staged database, media and labs into
  app-support. Files are moved, not copied, so 14 GB needs no extra space.
- **Unpublished content** is simply absent from the new database, so it is
  hidden; its files stay on disk and its progress is kept (the progress figures
  in `Session` count only published lessons). Republished content comes back
  with no new download.

### Error log (`data/error_log.dart`)

Every Dart error, every screen opened and every lesson part chosen are
appended to `errors.log` in the app's data folder
(`%APPDATA%\ZICTA\zedElearning Offline`). It restarts past 512 KB, keeping
the previous one as `errors.old.log`. A crash inside the Flutter engine leaves
no Dart error, but the last lines show where the learner was. Windows keeps a
crash dump in `%LOCALAPPDATA%\CrashDumps` as well.

## Look and feel

Colours and shapes copy the web platform (`elearning-v2-front-end`, branch
`azwel-branch`), so the two feel like one product:

| Element | Web source | Here |
|---|---|---|
| Sign-in panel: deep blue, bubbles, dot grid, coat of arms, illustration | `Pages/Auth/Login.jsx` | `profiles_screen.dart` `_Welcome` |
| Patterned top bar | `Pages/Dashboard.jsx` (`pattern/04.png`) | `app_shell.dart` `_TopBar` |
| Green greeting card with circles and student photo | `Pages/Dashboard.jsx` | `home_screen.dart` `_Greeting` |
| Tinted stat cards (orange, purple, green) | `Dashboard.jsx`, `Subject.jsx` | `common.dart` `StatCard` |
| Dark gradient sidebar, coloured lesson-count badges | `Components/Sidebar.jsx` | `app_shell.dart` `_Sidebar` |
| Subject colours and icons | `Sidebar.jsx` badges | `theme.dart` `subjectStyle` |
| Font: Figtree | `app.blade.php` | `assets/fonts`, bundled for offline use |

The mobile app supplied the zedElearning book logo (`mark.png`, also the app
icon) and the "no results" illustrations. Its purple theme was not copied,
because the web platform is the main one.

Asset sources are listed in [03-content-pipeline.md](03-content-pipeline.md#app-images).

## Tests (`test/`)

| File | Checks |
|---|---|
| `question_marking_test.dart` | Each marking rule, including escaping typed answers |
| `content_test.dart` | Every lesson is reachable and has content, no user data ships, search is safe, every one of the 6,144 questions can be answered correctly |
| `app_test.dart` | A learner signs up, studies a lesson, passes its assessment and checks progress and search. Also: privacy between learners, exams keeping their questions, every question type on screen, a narrow window, and opening every step of a sample of lessons |

The tests use the real bundled content, so build it first. See
[04-development.md](04-development.md#tests) for the switches that save
screenshots or open every lesson.

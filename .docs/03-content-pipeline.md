# 3. Content pipeline

The app's lessons come from the web platform's database. Nothing is typed in
by hand.

```
production MariaDB ──phpMyAdmin export──► elearning.sql  (about 1.1 GB; contains real user data)
                                              │
                     tool/build_offline_db.py │  keeps published content only
                     tool/clean_html.py       │  tidies HTML and fixes links
                                              ▼
              assets/sqlite_db_files/sqlLiteElearning.db   (about 30 MB, gitignored)
                                              │
                     tool/download_media.py   │  pictures (and optionally videos)
                                              ▼
                               offline_media/  (about 314 MB of pictures, gitignored)
                                              │
                     flutter build windows    │  copies both into the release
                                              ▼
                     build\windows\x64\runner\Release\  (ship this folder)
```

## Privacy rule

**The `.sql` export contains about 20,000 real users:** names, emails,
password hashes, answers and progress. Never commit it, ship it or put it
in the app.

`build_offline_db.py` reads only the curriculum tables, listed in
`CONTENT_TABLES`. It blanks author ids, and it fails if the users, answers
or progress tables end up with any rows. A test (`content_test.dart`,
"ships no user data") checks the same thing.

Keep exports somewhere access-controlled, and delete old ones once a
build is done.

## Getting an export

Ask the maintainer for access to the production database, and export it
with phpMyAdmin's default SQL format. The parser relies on phpMyAdmin's
layout: one `INSERT` per table and one row per line.

For development, when the public offline content API is deployed, download the
published database instead of handling a production SQL export:

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\download_offline_database.ps1
```

The script verifies the manifest's byte size and SHA-256, checks the SQLite
header, then installs the content-only database under `assets/sqlite_db_files/`.

## `tool/build_offline_db.py`

```
pip install beautifulsoup4
python tool/build_offline_db.py path/to/elearning.sql
```

It takes about a minute. Here is what it does:

1. **Creates the schema** from `tool/offline_schema.sql`. This mirrors the
   platform's curriculum tables, plus `questions` and an empty `answers`
   table, with indexes for the app's joins.
2. **Streams the dump** and inserts rows for the content tables only,
   keeping only the columns the schema has.
3. **Removes anything that shouldn't ship:** deleted rows, lessons not
   published (`status <> 3`), and everything reachable only through those. It
   retains drag-and-drop questions and their saved geometry and image fields,
   and removes any assessments left empty.
4. **Normalises the data:**
   - media paths: older uploads store a bare file name, but the server keeps
     them in `mediafiles/`;
   - videos: points `media_url` at the 480p copy when there is one, which is
     what can realistically ship offline;
   - question types: maps the platform's alias spellings to one name each,
     the same as `normalizeQuestionType()` in the web's
     `AssessmentController`;
   - options and answers: decodes double-encoded JSON, turns keyed objects
     into lists, drops empty options, and unwraps single answers stored as
     `["x"]`.
5. **Cleans every HTML field** with `clean_html.clean` (see below).
6. Compacts the database, prints row counts, and replaces the old file in
   one step.

Counts as of the September 2026 export: 3 grades, 15 subjects with lessons
(of 19), 1,175 lessons, 7,054 phases, 4,995 texts, 3,627 media items, 1,168
assessments and 6,144 questions.

## `tool/clean_html.py`

Most lesson HTML was pasted from Word into the web editor. Left as it is,
it shows odd fonts on PCs that don't have them, cuts tables off, and some
of its style settings crash the renderer. The cleaner:

- **Keeps** the author's choices: colours, sizes, bold and italic,
  alignment, table borders and shading, list styles. This follows the web
  team's rule that authored content must look the way the author made it.
- **Drops** Word and editor clutter: named fonts, `mso-*` styles, line
  heights, fixed widths and heights, `data-mce-*` attributes, comments, and
  empty spacer paragraphs.
- **Fixes links:** every `src` pointing at `…/storage/uploads/…` or
  `…/storage/mediafiles/…` is rewritten to
  `https://elearningzambia.com/storage/…`. This covers the old
  `zedelearning.chalotek.com` domain (which no longer responds) and relative
  paths like `../../../storage/…`. Video embedded as an `<iframe>` becomes
  `<video>`, so the app can play it.
- **Fixes tables:** flattens nested tables, which the renderer can't lay
  out, and works out column widths from the content so tables fit the page.

Cleaning halved the database (71 MB to 31 MB). The app then opened every
step of all 1,175 lessons without a display error.

About 230 pictures can't be recovered. Authors pasted them from Word as
`file:///C:/Users/...` or `blob:` links, so they never reached the server.
They are broken on the website too, and the app shows "Picture not
available" in their place.

## `tool/download_media.py`

```
python tool/download_media.py              # pictures: about 3,400 files, 314 MB
python tool/download_media.py --videos     # pictures and videos: several GB
```

It collects every media file the database refers to, both the lesson media
table and pictures embedded in text and questions. It then downloads
whatever `offline_media/` doesn't already have, with 4 connections at a time
to be gentle on the shared hosting. You can stop and rerun it at any time.
As of December 2026, 3,395 of 3,398 pictures downloaded; the other 3 are
missing on the server too.

## How the app finds media

`LocalMedia` (`lib/data/local_media.dart`) turns a URL under
`https://elearningzambia.com/storage/` into a relative path and looks for
that path in:

1. `<exe folder>\media\`: shipped with the app. `windows/CMakeLists.txt`
   copies `offline_media/` here during the build.
2. `%APPDATA%\ZICTA\zedElearning Offline\media\`: for media added later.

If the file isn't found, the picture or video streams from the web.

## Virtual labs

```
python tool/build_labs.py path/to/elearning-v2-front-end
```

This copies the 48 labs listed by `routes/web.php` and downloads their linked
JavaScript/CSS libraries into `offline_labs/` (about 240 MB in the current
bundle). Windows release builds copy it beside the app as `labs/`. The app's
WebView2 page serves these files over a local-only HTTP server.

The builder reads a local web-repository checkout; it does not log in to or
scrape the production site. To build from the live version, use a source snapshot
matching the commit deployed to production, then pass that checkout's path. Do
not assume the newest branch is deployed. If the deployed commit is unknown,
ask the web maintainer for the deployment commit or a source export first.
The builder needs internet access to download third-party libraries, but the
finished bundle runs offline.

## Live updates and installer build

The app's **Update lessons** page downloads the latest content from the website
selected under **Settings > Website address** (default `https://elearningzambia.com`).
The app appends `/api/offline/v1/` when it contacts the website. Address changes
require confirmation, are saved on that computer, and must use HTTPS. The same
website is used for lesson updates and installer builds.
The API must publish `manifest.json` and the matching content-only SQLite file
and media/lab files. Every listed file includes a relative path, byte size and
SHA-256 digest. The app stages and verifies downloads, then activates the
database before it opens SQLite on the next launch. Interrupted downloads keep
their partial files and resume with HTTP byte ranges when the user reconnects.
This applies to both **Update lessons** and **Build installer EXE**. The files
are rechecked against the manifest SHA-256 before activation or packaging. If a
new content release is published, old partials are discarded. Learner profiles,
progress and assessment results stay in the separate app-support database.

The response format is:

```json
{
  "format_version": 1,
  "version": "release-id",
  "database": {"path": "files/release-id/content.db", "size": 1234, "sha256": "<64 hex chars>"},
  "files": [
    {"path": "media/mediafiles/example.jpg", "url": "files/release-id/media/mediafiles/example.jpg", "size": 1234, "sha256": "<64 hex chars>"},
    {"path": "labs/labs.json", "url": "files/release-id/labs/labs.json", "size": 1234, "sha256": "<64 hex chars>"}
  ]
}
```

`database.path` and each file `url` resolve beneath the HTTPS API base URL.
Files are served from the same host, and file paths are limited to `media/`
and `labs/`. Generate this manifest from a verified content-only snapshot and
publish the database and files before publishing the manifest.

In **Settings**, **Update all content** checks the selected website and starts
downloading the newest complete content release. The **Update lessons** page
also remains available in the main navigation. In a developer checkout, Settings
also shows **Build installer EXE**. It asks where to save the setup file, then
`tool/build_offline_package.ps1` downloads the live content snapshot and compiles
the current Windows app with that content. Flutter and Inno Setup 6 must be
installed on the developer computer.

The privacy-safe Laravel API implementation is in the sibling web checkout at
`C:\Users\mulum\Desktop\Lab\MOE\elearning-v2-front-end`. Its routes expose
`/api/offline/v1/manifest.json` and versioned files. Run
`php artisan offline:publish-content` to prebuild a snapshot. The manifest route
also rebuilds the snapshot when curriculum content changes. The code exports an
allowlist of curriculum tables and excludes user accounts, passwords, learner
answers, progress and attempt records. The endpoint code still needs to be
deployed to `elearningzambia.com` before the desktop app can fetch production
content. To include updateable labs, publish the lab bundle under
`public/offline-content/labs/`; if the manifest omits labs, the installer build
keeps its existing local labs bundle.

## Updating content

Activity export revision 3 retains drag-and-drop assessments, resolves backgrounds
from the uploads disk and legacy public storage, and embeds saved image-piece
lists in the exported SQLite database. The desktop uses those saved pieces and
only crops the background for legacy activities without saved pieces. Backgrounds,
assessment option images, hints and practical-activity illustrations are included
in the media manifest. Missing referenced files stop publication with an error.

After deploying this publisher change, run **Offline content > Build now** on the
web and wait for **Ready**, then **Update all content** on the desktop and restart.
Rebuild installers after that publication so they include the corrected snapshot.
Existing installers cannot recover resources omitted from their old manifest.

1. Get a fresh export.
2. Run `build_offline_db.py`, then `download_media.py`, which only fetches
   new files.
3. Run `flutter test` to confirm nothing broke.
4. Run `flutter build windows --release` and ship the folder.

Learners keep their progress: it lives in a different database, keyed by the
platform's lesson ids, which don't change.

## App images

Brand images in `assets/images/`, and where each came from:

| File | Source |
|---|---|
| `mark.png`, app icon | Mobile app `assets/images/app_launcher_icon.jpg` (the book mark, cut out) |
| `learn_online.png` | Web `public/learners/assets/images/element/02.svg`, rendered (used on the web login page) |
| `student.png` | Web `public/learners/assets/images/element/07.png` |
| `pattern.png` | Web `public/learners/assets/images/pattern/04.png` (dashboard banner) |
| `coat_of_arms.png` | Web `public/assets/auth/images/coa.png`, caption removed |
| `zictalogo.png` | Original offline app, trimmed and resized |
| `error.png` | Web `element/error404-01.svg`, rendered |
| `no_matches.png`, `nothing_yet.png` | Mobile app `search-no-result.jpg`, `no-result-document.jpg`, trimmed |
| `assets/fonts/Figtree-*.ttf` | Google Fonts, under the SIL Open Font License (`OFL.txt`) |

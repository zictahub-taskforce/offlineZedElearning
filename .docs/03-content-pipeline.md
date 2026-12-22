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

The **live package includes the labs**. The web platform's publisher builds them
on every **Build now** from the lab pages the website already deploys in
`public/public_html`:

- every lab file is packaged under `labs/`, with `labs/labs.json` listing the
  48 labs from `config/virtual_labs.php` (the same list the website's lab viewer
  uses: Physics 21, Mathematics 10, Chemistry 9, Biology 8);
- pages that load jQuery, Bootstrap, Chart.js, three.js and so on from the
  internet are rewritten to use copies in `labs/vendor/`. The 35 copies (4.8 MB)
  live in the web repo under `resources/offline-labs/vendor`. Tracking scripts
  are left alone and simply fail offline.

A changed lab page, library copy or lab list makes a new package version.

`tool/build_labs.py path/to/elearning-v2-front-end` still builds the same bundle
locally into `offline_labs/`, for development without the live package. It is
also how the library copies were first collected: rerun it if a lab gains a new
library, then copy `offline_labs/vendor` into the web repo's
`resources/offline-labs/vendor`.

## The live package

The web platform's **CDC → Offline content** page builds the package. **Build
now** runs the build in short steps from the page itself, so it needs no
terminal, cron or queue worker; **Pause** and **Continue** work at any point,
and closing the page pauses it. Each build is a frozen snapshot: every file is
copied into the version's own folder, so a published version never changes
under a download. Files that are referenced but missing on the server are left
out and listed in the manifest's `omitted_files`, without blocking the release.

`/api/offline/v1/manifest.json` describes the current version:

```json
{
  "format_version": 1,
  "version": "<64 hex chars>",
  "database": {"path": "files/<version>/content.db", "size": 1234, "sha256": "<64 hex>"},
  "database_gzip": {"path": "files/<version>/content.db.gz", "size": 456, "sha256": "<64 hex>"},
  "files": [
    {"path": "media/mediafiles/example.jpg", "url": "files/<version>/raw/<hex of path>", "size": 1234, "sha256": "<64 hex>"},
    {"path": "labs/labs.json", "url": "files/<version>/raw/<hex of path>", "size": 1234, "sha256": "<64 hex>"}
  ],
  "omitted_files": [{"path": "uploads/x.png", "reason": "source_missing"}]
}
```

- `path` is where the file goes on the learner's computer; `url` is where to
  fetch it. File addresses are opaque (`raw/<hex>`) and served as plain binary
  with `no-transform`, so the hosting CDN cannot "optimise" images and change
  their bytes, which would fail the fingerprint check.
- The app downloads `database_gzip` when offered (about 13 MB instead of 39 MB)
  and checks the unpacked file against `database`.
- Downloads resume with HTTP byte ranges.

As of December 2026 the live package holds about 5,000 files: 14.4 GB of media
(1,204 videos at full quality) and a 39 MB database.

## How learners get updates

See [02-architecture.md](02-architecture.md#content-updates) for the app side.
In short:

1. The app checks the website shortly after opening and every hour. When the
   website has a newer version, a banner says **New lessons are available**.
2. **Download update** fetches only what changed. Files already on the computer
   are reused, whether they came from the installer or an earlier update; that
   includes files that were unpublished and later published again.
3. The download runs in the background while the learner uses the app; the
   banner shows its progress on every page. A dropped connection, a pause or
   closing the app loses nothing: it carries on from where it stopped (by
   itself at the next start, unless the learner paused it).
4. The update installs the next time the app opens.

Unpublished content is hidden, not deleted: each version's database contains
only what is published, so a lesson taken down on the website disappears with
the next update. Its pictures and videos stay cached, and the learner's progress
is kept. If the lesson is published again, it reappears with that progress and
needs no fresh download.

## Building an installer

**Settings → Build installer EXE** in a developer checkout, or
`tool/build_offline_package.ps1`, downloads the live package (reusing what this
computer already has), builds the app and makes an Inno Setup installer: a
setup EXE plus `-1.bin`, `-2.bin`… data parts, which must stay together. See
[04-development.md](04-development.md).

The installer also contains `content-manifest.json` describing its content. An
installed computer therefore counts that content as current, and its first
update downloads only what changed since the installer was built. Installing a
newer installer over a computer that downloaded updates switches it to the
installer's content; downloaded media stays cached for reuse.

## Building content locally

For development without the live package:

1. Get a fresh database export (see above).
2. Run `build_offline_db.py`, then `download_media.py`, which only fetches
   new files.
3. Run `flutter test` to confirm nothing broke.

Or fetch the live database with `tool/download_offline_database.ps1`.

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

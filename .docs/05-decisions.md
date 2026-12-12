# 5. Decisions and their reasons

Read this before changing something that seems odd. Most of these were
deliberate.

### The FlutterFlow screens were replaced with hand-written code

The 2024 app was a FlutterFlow export: about 20,000 lines of generated
screens, many of them unused drafts. When revived in December 2026:

- every lesson crashed on first open;
- 1,810 blocks of lesson text never showed, because media typed as "text"
  was skipped;
- quiz marking was wrong, options appeared twice, and exams reshuffled while
  being answered;
- progress was keyed by a hash that changed after a restart, so it was lost;
- the window was fixed at 1390×940 or larger with no close button, which
  doesn't fit a 1366×768 school laptop;
- in dark mode the sidebar was unreadable, and half the buttons did nothing.

Fixing it screen by screen would have cost more than rewriting. The new app
is about 4,100 lines and follows ordinary Flutter conventions. **It can no
longer be edited in FlutterFlow.** The old code is still in git history.

### The design follows the web platform, not the mobile app

The web and mobile apps don't share a look: web is blue, navy and green with
Figtree, mobile is purple with Nunito. The web is the main platform and
already used the same blue, so the offline app follows it. The mobile app
contributed only its logo and empty-state pictures. If the mobile app is
restyled later, do it from the web too.

### Content ships as a bundled SQLite file built from a database dump

There was no API for exporting content. A planned `/exportu` endpoint was
never built. A dump plus a script needs nothing new on the server, and
anyone with phpMyAdmin access can do it. The cost: content is only as fresh
as the last build.

### Learner data is in a separate database

So that shipping new content (replacing one file) can never wipe progress,
and so that a learner's data can be synced or deleted on its own.

### The content database is opened where it is installed

On Windows, Flutter assets are plain files. Opening the database in place
avoids copying 30 MB on first run, and avoids a stale copy surviving an
update. The 2024 version copied it once and never again, so updates never
reached learners.

### SQLite through FFI (`sqflite_common_ffi`), not `sqflite`

`sqflite` has no Windows implementation. The 2024 app would have failed at
startup on Windows.

### Authors' colours and sizes are kept; their fonts are not

The web team decided that learner content must look the way the content
developer made it, using a contrast check rather than forced overrides. Font
names are the exception: they come from Word (Bookman Old Style, Calibri,
Times) and a school PC may not have them, so they are removed and the app's
font is used.

### Marking follows the web and mobile rules exactly

A learner should get the same mark on any platform. The rules come from the
web's `Assessment.jsx` and the mobile app's `quiz_page_widget.dart`.
`content_test.dart` checks that every one of the 6,144 questions can be
answered correctly.

### Videos use the 480p copy

The server encodes videos at several qualities. 480p is the only size that
can realistically ship offline, and it streams better on weak connections
too.

### Drag-and-drop questions are left out

There are only 8, and they need image pieces the server cuts out when the
question is opened. Leaving them out is better than showing questions that
can't be answered.

### Profiles have no passwords

They exist only on one shared computer, and passwords would mostly get
forgotten. The trade-off: anyone at that computer can open anyone's profile.
Fine for practice; not fine for exams that count.

### The 2024 storage keys are kept

Profiles still use the key `ff_users`, so profiles from the old app carry
over.

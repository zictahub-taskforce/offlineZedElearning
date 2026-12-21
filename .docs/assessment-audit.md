# Assessment and activity audit — 21 December 2026

Compared the desktop with the web Assessment page, question components, publisher,
lab routes, and mobile quiz/exam and practical activity renderers.

## Corrections

- Checklist selection limits match web/mobile; grading follows the current web rule
  (correct ticks minus incorrect ticks, minimum zero). Mobile currently uses hit-only
  grading, so the two reference implementations are not identical.
- True/false supports the web's t/f, 1/0 and yes/no aliases.
- Result review resolves indexed option answers and string blank IDs.
- Legacy blank answers stored as a plain list in `answers` are retained and rendered.
- Both legacy 600×600 activity canvases and explicit canvas dimensions are supported.
- Activity backgrounds and saved piece files with bare filenames resolve under uploads.
- Image paths inside saved piece arrays are included in the live manifest; the desktop
  reads their downloaded files. Embedded base64 pieces still work.
- Image loading ignores obsolete asynchronous completions after changing activities.
- Practice exam selection includes drag-and-drop and word-based blank questions whose
  answers are stored in dedicated fields, rather than only `correct_answer`.
- Failed result saves preserve the learner's answers and allow retrying.
- Website lab-viewer and direct lab-file links route to the installed lab catalogue.
  Missing catalogue entries open the offline labs list. External websites are not remapped.

## Content findings that still require an updated package or editorial work

The local bundled SQLite database contains 6,144 questions: 2,931 multiple choice,
1,602 true/false, 1,472 short answer, 89 blanks, and 50 checklists. It has no drag-and-drop
assessment rows. Synthetic export and widget fixtures cover that type separately.

The 270 practical activities reference 540 background/piece files absent from this
checkout's `offline_media` directory. This is a local-bundle finding, not evidence that
the files are missing on the live server. Deploy the updated publisher, publish the
live package, then download its complete manifest before distributing an installer.
Saved piece file contents are embedded in the exported database; referenced image
files are included separately in the manifest.

74 local questions have no stored answer key (73 short answer, one multiple choice).
They cannot be automatically scored; the desktop explains that and excludes them
from the denominator. Question 36 has contradictory option lettering in its answer
key. Its intended answer must be confirmed by an editor rather than invented.

Web and mobile also differ in blank punctuation normalization and support for the
any-order flag. The desktop retains punctuation-sensitive internal scientific
notation, ignores surrounding punctuation, and honors the explicit any-order flag.

## Verification scope

Final checks: 53 Flutter tests passed, Flutter analysis reported no issues, 16
Laravel offline publisher tests passed (105 assertions), and eight assessment
submission tests passed. PHP syntax and whitespace checks passed.

Flutter regression coverage includes real bundled lesson navigation, answering each
supported control, retaining exam questions, saving results/progress, packaged piece
images, placement/movement/reset, local lab serving and lab URL resolution.
Laravel export tests cover legacy/current formats, activity files and piece dependencies,
privacy, unpublished content removal, resumption and missing-file omission.

These are local automated checks. They do not certify every live authored question,
every simulation's interactive behavior, or a fresh installer containing live content.
No live deployment or installer distribution was performed by this audit.

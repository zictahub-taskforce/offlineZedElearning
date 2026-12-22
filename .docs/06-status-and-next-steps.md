# 6. Status and next steps

As of 22 December 2026.

## Working and verified

| Area | State |
|---|---|
| Windows app | Release build runs on Windows 11, sized for 1366×768 and up |
| Lessons | Every step of every bundled lesson opens without a display error (tested) |
| Assessments and exams | Multiple choice, true/false, short answer, checklist, fill-in-the-blanks and drag-and-drop; marking matches the web platform (see [assessment-audit.md](assessment-audit.md)) |
| Practical activities | Drag-and-drop activities work, with their backgrounds and pieces packaged |
| Profiles | Progress and results saved per learner, kept private, kept across updates (tested) |
| Video | Plays on Windows, from the computer or streamed (checked by hand) |
| Virtual labs | 48 simulations run offline in the app's built-in browser |
| Live package | Built from **CDC → Offline content → Build now** on the website, in resumable steps; no terminal needed. Served at `/api/offline/v1/` |
| Updates | Checked at start and hourly; banner when new content exists; downloads only what changed, in the background across pages, resumes (also after a restart), pauses, retries; unpublished content hidden, not deleted |
| Installer | **Settings → Build installer EXE** (developer checkout) makes a multi-part Inno Setup installer with all live content, including full-quality video |

The live package on 22 December 2026 held 5,014 files: 14.4 GB of media,
including 1,204 videos, and a 39 MB database. Full-quality video is deliberate:
installers travel by USB, like a video game.

## Waiting on deployment

The web platform's `azwel-branch` has changes the live site doesn't have yet.
Once they are deployed:

1. Press **Build now** on **CDC → Offline content** and wait for **Ready**.
   This publishes a new version that includes:
   - **the virtual labs** (the current live package has none);
   - **repaired pictures** in 18 answers and questions whose HTML was saved
     with its quotes escaped twice;
   - the newer publisher's handling of practical-activity backgrounds (49
     activity images under `practicalactivities/` were missing from the
     current live package) and of files missing on the server.
2. Run the app's update, or build a new installer, to pick it up.

After that, check the result with the audit in
[assessment-audit.md](assessment-audit.md#checking-a-live-package).

## Known limits

| Limit | Detail |
|---|---|
| 74 questions can't be marked automatically | 73 are open writing tasks (essays, letters, reading practice) and one has no key. The app labels writing tasks as teacher-marked and leaves them out of the score |
| About 10 pictures are gone from the server | Referenced by lessons but missing on disk (the server returns 403). The publisher lists them in the manifest's `omitted_files`; the content team must re-upload them |
| About 230 pictures were never uploaded | Pasted from Word as links to the author's own computer. They are broken on the website too |
| Maths written in LaTeX shows as plain text | Rare in the content (a handful of `$...$`); the web uses MathJax |
| No textbooks or past papers | The web has the files under `public/learners` |
| Results stay on the computer | Nothing syncs to the web platform yet |
| Labs that need the internet | A few simulations call outside sites; trackers and ads simply fail offline |

## Open work in the other repos

Some security details are deliberately not written here, because this repo
may be public.

- **Mobile API:** some endpoints need to identify the user from their login
  token. The web and mobile apps must change together. This also fixes mobile
  lesson progress not saving for most users.
- **Mobile app:** its `azwel-branch` and `brian-branch` have diverged and need
  merging. Its checklist marking differs from the web's (see the audit).

## Suggested next steps

In rough order of value:

1. **Deploy and rebuild** as above, then check the package.
2. **Sync results back:** upload `attempts` and `lesson_progress` when online.
   The tables already use the platform's ids. This needs a token-based endpoint
   on the web platform.
3. **Video choice per grade:** optional smaller installers, for example one per
   grade, if a single 15 GB installer proves awkward to copy.
4. **Maths rendering:** add `flutter_math_fork` for the few LaTeX expressions.
5. **Teacher view:** a class summary across the profiles on one computer.
6. **Rename the Dart package** from `school_platform_windows`, updating the
   test imports at the same time.

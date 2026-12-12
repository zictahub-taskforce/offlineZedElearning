# 6. Status and next steps

As of 12 December 2026.

## Working and verified

- **Windows release build**, run on Windows 11 with a 1366×768 minimum in
  mind.
- **Lessons:** every step of all 1,175 lessons opens without a display
  error, which is tested.
- **Assessments and exams:** marking, results and review. Every question can
  be answered correctly, which is tested.
- **Profiles:** progress and results are saved and kept private between
  learners, which is tested.
- **Video:** playback on Windows, both downloaded and streamed, checked by
  hand.
- **Pictures offline:** 3,395 of 3,398 downloaded.

## Known limits

| Limit | Detail |
|---|---|
| Videos need internet unless downloaded | Run `download_media.py --videos`. It's several GB, so consider shipping on a USB drive |
| About 230 pictures missing | Pasted from Word; they never reached the server. The content team must re-upload them on the web |
| 8 drag-and-drop questions left out | See [05-decisions.md](05-decisions.md) |
| Maths written in LaTeX shows as plain text | Rare in the content (a handful of `$...$`); the web uses MathJax |
| No textbooks, past papers or virtual labs | The 2024 buttons for these did nothing and were removed. The web has the files under `public/learners` and `public/labs` |
| Results stay on the PC | Nothing syncs to the web platform yet |
| No installer | Ship the build folder |

## Open work in the other repos

Security work on the web platform and mobile app came up during the
handover. Details are deliberately not written here, because this repo may
be public. Ask the maintainer.

- **Web platform:** security fixes are committed on its `azwel-branch` but
  not yet deployed. Deploying needs a merge into `main`, an upload, and
  `php artisan migrate` on the server.
- **Mobile API:** some endpoints need to identify the user from their login
  token. The web and mobile apps must change together. Doing this also fixes
  mobile lesson progress not saving for most users.
- **Mobile app:** its `azwel-branch` and `brian-branch` have diverged and
  need merging.

## Suggested next steps for this app

In rough order of value:

1. **Installer:** an Inno Setup or MSIX package, so schools get a Start-menu
   entry and an uninstaller.
2. **Sync results back:** upload `attempts` and `lesson_progress` when online.
   The tables already use the platform's ids. This needs a token-based API
   endpoint on the web platform.
3. **Content update without reinstalling:** a small endpoint on the web
   platform that serves the built database and a version number, which the
   app checks when online.
4. **Video pack:** decide which videos to ship, perhaps per grade, and
   distribute them on USB.
5. **Maths rendering:** add `flutter_math_fork` for the few LaTeX
   expressions.
6. **Teacher view:** a class summary across the profiles on one PC.
7. **Rename the Dart package** from `school_platform_windows`. Update the
   test imports at the same time.

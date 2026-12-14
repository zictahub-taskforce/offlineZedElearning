# 4. Development

## Set up a Windows machine

1. **Flutter**, stable channel. Last tested on 3.44.2 (Dart 3.12).
2. **Visual Studio 2022 Build Tools** with the *Desktop development with C++*
   workload:
   ```
   winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --override "--passive --wait --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended"
   ```
3. **Developer Mode** on: *Settings → System → For developers*. Flutter
   needs it to build Windows plugins. Without it the build fails with a
   symlink error.
4. **Python 3** with `pip install beautifulsoup4`, for the content tools.
5. Check with `flutter doctor`. *Windows Version* and *Visual Studio* must be
   ticked.

## Get running

```
git clone https://github.com/zictahub-taskforce/offlineZedElearning
cd offlineZedElearning
git switch azwel-branch
flutter pub get
python tool/build_offline_db.py path/to/elearning.sql   # see 03-content-pipeline.md
python tool/download_media.py                           # optional: pictures offline
python tool/build_labs.py path/to/elearning-v2-front-end # optional: labs offline
flutter run -d windows
```

Without the content database the app can't open its lessons. It shows an
error screen saying so.

## Tests

```
flutter analyze        # should print "No issues found!"
flutter test           # 19 tests, about 20 seconds; needs the content database
```

Optional switches for `test/app_test.dart`:

| Variable | Effect |
|---|---|
| `ZED_SHOTS=<folder>` | Saves a PNG of each screen the tests visit. Use it to review design changes |
| `ZED_LESSON_STEP=1` | Opens every step of every lesson instead of every 60th lesson. Takes about 7 minutes. Run it after changing `ContentHtml` or `clean_html.py` |

```
# PowerShell
$env:ZED_LESSON_STEP=1; flutter test test/app_test.dart --plain-name "lessons from across"
```

`flutter analyze` only checks this project's code. A package that no longer
compiles with the current Flutter shows up only in `flutter test` or
`flutter build`, so run one of those after changing dependencies.

## Release build

```
flutter build windows --release
```

Ship the whole `build\windows\x64\runner\Release\` folder. The app and
pictures take about 370 MB; the current virtual-labs bundle adds about 240 MB,
and videos add several GB. It holds:

- `zedelearning_offline.exe` and the plugin DLLs, including `sqlite3.dll`
  and `video_player_win_plugin.dll`;
- `data\flutter_assets\`: the content database, fonts and images;
- `media\`: a copy of `offline_media/`.
- `labs\`: a copy of `offline_labs/`, when the labs were built.

Copy it to the school PC (for example into `C:\Program Files\zedElearning
Offline\`) and make a shortcut to the exe. There is no installer yet; see
[06-status-and-next-steps.md](06-status-and-next-steps.md).

To update a PC, replace the folder. Learner data in `%APPDATA%` stays.

## Version and names

| | Where | Value |
|---|---|---|
| Version | `pubspec.yaml` `version:` | `2.0.0+2` |
| Window title | `lib/main.dart`, `windows/runner/main.cpp` | zedElearning Offline |
| Exe name | `windows/CMakeLists.txt` `BINARY_NAME` | `zedelearning_offline` |
| Company and product | `windows/runner/Runner.rc` | ZICTA / zedElearning Offline |
| Dart package name | `pubspec.yaml` `name:` | `school_platform_windows` (left from 2024; tests import it) |

**Changing the company or product name in `Runner.rc` moves the learner-data
folder** (`%APPDATA%\<Company>\<Product>`). Every learner would lose their
progress unless you move their data too.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `Building with plugins requires symlink support` | Turn on Developer Mode |
| `Unable to find suitable Visual Studio toolchain` | Install the Build Tools with the C++ workload |
| App starts, then fails: `Failed to load dynamic library 'sqlite3.dll'` | The native-assets block in `windows/CMakeLists.txt` is missing. It copies `build/native_assets/windows/` next to the exe |
| CMake error `No target "school_platform_windows"` | Stale build cache after a rename. Delete `build\windows` |
| `Method not found: 'matches'` in `flutter_html` | The `html` package was upgraded. Keep `html: ">=0.15.4 <0.15.7"` until `flutter_html` is fixed upstream |
| Lessons show blocks instead of letters in tests | Normal in `flutter test` for fonts that aren't bundled. The real app uses system fonts as fallback |
| A rebuilt database won't replace the old one (`Access is denied`) | Something still has it open: the running app or `download_media.py`. Close it and rerun |
| Pictures broken in the app but fine on the website | The link wasn't rewritten. Check `clean_html.STORED_FILE` covers the path, then rebuild the database |

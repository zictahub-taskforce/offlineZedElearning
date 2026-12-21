# Windows setup, run and installer guide

This guide covers two jobs:

1. Run the app while developing it.
2. Build one installable EXE with the latest lessons and media from the live website.

## 1. Install the developer tools

On a Windows 10 or 11, 64-bit computer, install:

- **Git**
- **Flutter stable** (the project requires Dart 3.9 or later; Flutter 3.44.2 was last recorded as tested)
- **Visual Studio** or **Build Tools for Visual Studio** with the **Desktop development with C++** workload and Windows SDK
- **Python 3** for the optional database, media and virtual lab preparation tools
- **[Inno Setup 6 or 7](https://jrsoftware.org/isdl.php)** to create the installable setup EXE

After installing Flutter, add its `bin` folder to PATH and open a new terminal.
Check the Windows compiler setup with:

```powershell
flutter doctor -v
```

The Windows and Visual Studio checks should pass. Enable **Windows Developer Mode** if Flutter reports that it cannot create symlinks.

## 2. Clone the project

In PowerShell:

```powershell
git clone https://github.com/zictahub-taskforce/offlineZedElearning.git
cd offlineZedElearning
git switch azwel-branch
flutter pub get
```

If the team has agreed to use a different branch, switch to that branch instead of `azwel-branch`.

## 3. Run the app locally

From the project folder, run:

```powershell
flutter run -d windows
```

This command builds the current source in Debug mode and opens it. Use it after pulling code or changing Dart files. Do not start the old `build\windows\x64\runner\Debug\zedelearning_offline.exe` directly when you need to see new code; that EXE only changes after a new build.

The app needs a generated lesson database. Generated content files are deliberately excluded from Git, so a clean clone may not be able to open lessons until the database is prepared. To create a local development copy from an authorized phpMyAdmin SQL export:

```powershell
python -m pip install beautifulsoup4
python tool/build_offline_db.py "C:\path\to\elearning.sql"
```

If the public offline content API is deployed, a SQL export is not needed for local development. Download and verify the published SQLite lesson database with:

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\download_offline_database.ps1
```

This prepares the lesson database used by `flutter test` and `flutter run`. It does not download pictures or videos; media streams from the website when online. The database contains published curriculum content only. The download is checked against the API manifest's size and SHA-256 before it replaces the local file.

Optional local media and lab preparation:

```powershell
python tool/download_media.py                 # pictures
python tool/download_media.py --videos        # pictures and videos; several GB
python tool/build_labs.py "C:\path\to\elearning-v2-front-end"
```

Keep database exports private and out of Git. The database builder exports published curriculum content only; it does not copy learner accounts, assessment attempts or progress. See [03-content-pipeline.md](03-content-pipeline.md) for the source and generated file details.

### Git Bash commands

The Flutter commands are the same in Git Bash:

```bash
cd /c/path/to/offlineZedElearning
flutter pub get
flutter run -d windows
```

If Git Bash cannot find `flutter`, add `C:\flutter\flutter\bin` to Windows PATH, open a new Git Bash window, and retry. In Git Bash, use `/c/...` paths or forward slashes; a Windows path beginning `C:\...` is not a runnable shell command there.

## 4. Build an installer with the latest live content

This is the release workflow for creating a setup EXE to copy to other computers. Run it on the Windows developer computer that has this project checkout. The installer compiler is a developer tool; it is not bundled into the learner app or the generated installer. Each computer that builds an installer must install Flutter, the Windows C++ build tools and Inno Setup 6 or 7 first. The [official Inno Setup downloads page](https://jrsoftware.org/isdl.php) has both versions. After installing it, reopen the app or terminal and retry the build. If the build reports `Inno Setup 6 or 7 is required`, the compiler is missing or the build process cannot find it.

The build computer also needs an internet connection and the live website must have the offline content API deployed and reachable. By default the app reads from `https://elearningzambia.com`; the builder adds `/api/offline/v1/` in the background. Virtual labs are included when the live content manifest publishes the lab bundle. Ask the web platform team to publish it if the installer must contain all current labs.

### Option A: Build from the running app

1. Run `flutter run -d windows` from this project folder.
2. Open **Settings** and confirm the **Website address** is the website root, for example `https://elearningzambia.com`.
3. Choose **Build installer EXE** and select where to save the setup file.
4. Keep the computer online and wait for the build to finish. The builder fetches the published lesson database, media and labs listed by the live manifest, verifies downloaded files, builds the Windows Release app, then creates the installer.

The button is available when the running app can find this developer checkout. It is intended for the developer computer; an installed copy does not include the build scripts.

### Option B: Build from PowerShell

From the project folder, choose the installer file and output folder:

```powershell
./tool/build_offline_package.ps1 `
  -WebsiteUrl "https://elearningzambia.com" `
  -OutputFile "D:\Offline Releases\zedElearningOfflineSetup.exe"
```

PowerShell creates the destination directory if needed. The website address must be the secure root URL only: do not append `/api/offline/v1/`.

The script downloads the live manifest, then reuses and verifies matching content already downloaded by the app in `%APPDATA%\ZICTA\zedElearning Offline`. It downloads any missing or changed files, validates sizes and SHA-256 checksums, prepares the local content bundle, builds the Release app, and runs Inno Setup to create the installer. Since the full package exceeds the maximum size for one EXE, Inno Setup writes the selected setup EXE plus one or more `-1.bin`, `-2.bin`, and later data parts beside it. Keep all of these files together in the same folder. The app version in the installer comes from `version:` in `pubspec.yaml`.

### Network interruptions and disk space

If the connection drops, run the same build again with the same website address. Partial downloads are kept in the Windows temporary folder and resume when the server supports byte-range requests. Completed files are checked against the live manifest before use. If the manifest changes, the next build uses the new content snapshot.

Videos can make the installer several gigabytes. Leave enough free disk space for the temporary download, the Release build and the final installer. Do not delete the `zed-offline-*` staging folder while a build is paused if you want it to resume.

### API or website errors

The builder reads:

```text
https://elearningzambia.com/api/offline/v1/manifest.json
```

If it cannot read the manifest or download a file, check that the computer is online and the website address is correct. If those are correct, ask the web platform team to check that the offline content API is deployed and that its manifest and content files are publicly reachable. Correct a changed website root in **Settings > Website address**, then retry.

## 5. Install and update on another computer

Copy `zedElearningOfflineSetup.exe` and every `zedElearningOfflineSetup-*.bin` data part to the same flash drive folder or shared folder. Keep all parts together. On the target 64-bit Windows computer, run the EXE from that folder and follow the setup prompts. The installer may request administrator permission so it can install under Program Files. After installation, lessons, included media and labs are available without internet.

Each learner's progress and assessment results are stored separately in:

```text
%APPDATA%\ZICTA\zedElearning Offline
```

To update lessons on an installed computer, connect to the internet and use **Settings > Update lessons**. To create a new offline installer for other computers, repeat the installer build above. Reinstalling the app does not replace the separate learner data folder.

## Troubleshooting

| Message or symptom | What to do |
|---|---|
| `flutter` is not recognized | Add Flutter's `bin` directory to PATH and reopen the terminal. |
| `Building with plugins requires symlink support` | Enable Windows Developer Mode, then run the command again. |
| `Unable to find suitable Visual Studio toolchain` | Install Visual Studio or Build Tools with the Desktop development with C++ workload and Windows SDK. |
| The app cannot open lessons after cloning | Generate the local SQLite database from an authorized SQL export as shown above. |
| `Inno Setup 6 or 7 is required` | Inno Setup is not bundled with the app. Install Inno Setup 6 or 7 from the [official downloads page](https://jrsoftware.org/isdl.php) on the developer computer, reopen the app or terminal, and rerun the installer build. |
| The manifest or downloads cannot be reached | Check the website root and ask the web team to verify the live offline content API. |
| The build says a file is incomplete after a network cut | Keep the staging files and rerun the same build command to resume. |
| `Access is denied` while rebuilding | Close the running app if it is locking the Release files, then rebuild. |

## Useful commands

```powershell
flutter pub get                 # restore Dart/Flutter packages
flutter run -d windows          # compile and launch a Debug app
flutter analyze                 # static analysis
flutter build windows --release # portable Release folder, not the setup EXE
```

For the shareable setup EXE with current live lessons, use **Build installer EXE** in Settings or `tool/build_offline_package.ps1` above. A plain `flutter build windows --release` does not download new live content or create an installer; it packages whatever generated content is already in this checkout.

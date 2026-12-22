# Getting started

How to run the offline app on your computer and build the installer that
goes on a flash drive. Do the steps in order.

## What your computer needs

- Windows 10 or 11, 64-bit
- Administrator rights, to install the tools below
- Internet, to download the lessons and videos
- Free disk space:
  - about **5 GB** just to run the app
  - about **60 GB** to build the installer (the lessons and videos are
    14 GB, and the build keeps a few copies of them while it works)

## 1. Install the tools (once)

| Tool | What it's for | Where to get it |
|---|---|---|
| **Git** | Downloading the code | <https://git-scm.com/download/win> |
| **Flutter** (stable, 3.44 or newer) | Building the app | <https://docs.flutter.dev/get-started/install/windows/desktop> |
| **Visual Studio 2022 Build Tools** with **Desktop development with C++** ticked | Flutter needs it to build Windows apps | <https://visualstudio.microsoft.com/downloads/> (under *Tools for Visual Studio*) |
| **Inno Setup 7** (or 6) | Packing the installer. Only needed to build the installer | <https://jrsoftware.org/isdl.php> |

Then:

1. Turn on **Developer Mode**: *Settings → System → For developers → Developer Mode*.
2. Open a new terminal and run `flutter doctor`. The **Windows** and
   **Visual Studio** lines must show a tick.

The virtual labs need Microsoft Edge WebView2. It's already part of Windows 11.
On Windows 10, install the *Evergreen Runtime* from
<https://developer.microsoft.com/microsoft-edge/webview2/> if labs show a blank page.

## 2. Get the code

```powershell
git clone https://github.com/zictahub-taskforce/offlineZedElearning.git
cd offlineZedElearning
git checkout azwel-branch
flutter pub get
```

## 3. Get the lessons

The lessons aren't in git. Download them from the website:

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\download_offline_database.ps1
```

Pictures and videos aren't downloaded by this step. The app streams them while
you're online. To have them offline, build the installer (step 5).

## 4. Run the app

```powershell
flutter run -d windows
```

The app opens. Press `q` in the terminal to close it. Run the same command
again after pulling new code.

## 5. Build the installer for the flash drive

Choose either way. Both do the same thing.

**From the app:** run it (step 4), then go to **Settings → Build an offline
installer → Build installer EXE** and choose where to save it.

**From a terminal:**

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\build_offline_package.ps1
```

The build downloads everything published on the website (about 15 GB the
first time), checks every file, builds the app and packs the installer.

- **If it stops** (the internet cuts out or the computer turns off), run it
  again. It carries on from where it stopped and keeps what it already downloaded.
- **Next time** it only downloads what changed on the website.

### Where the results are

| Folder | What's in it | Use it to |
|---|---|---|
| `dist\` (or the folder you chose in the app) | `zedElearningOfflineSetup.exe` plus `-1.bin` to `-7.bin` (14 GB in total) | **Copy to the flash drive.** Copy all the files together into one folder |
| `build\windows\x64\runner\Release\` | The ready-to-run app with all lessons, videos and labs | Run `zedelearning_offline.exe` straight from it, or copy the whole folder to another computer without installing |

## 6. Install on a learner's computer

1. Copy the whole folder of installer files from the flash drive onto the
   computer, or run it from the drive.
2. Double-click `zedElearningOfflineSetup.exe` and follow the steps.
3. Open **zedElearning Offline** from the Start menu or the desktop.

It works without internet. When it's online, it checks the website every hour
and downloads only new or changed lessons.

## If something goes wrong

| Message | Fix |
|---|---|
| `Building with plugins requires symlink support` | Turn on Developer Mode (step 1) and try again |
| `Unable to find suitable Visual Studio toolchain` | Install the Build Tools with **Desktop development with C++** ticked |
| `Inno Setup 6 or 7 is required` | Install Inno Setup, close the terminal, open a new one, try again |
| `LZMA_Encode failed` | Run the build again |
| The app closes by itself | Send `%APPDATA%\ZICTA\zedElearning Offline\errors.log` to the team |

## Don't commit

Never add `dist\`, `offline_media\`, `offline_labs\` or
`assets\sqlite_db_files\` to git. They're huge and are made by the steps
above. They're already in `.gitignore`.

More detail: [.docs/04-development.md](.docs/04-development.md).

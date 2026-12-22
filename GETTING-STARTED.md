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

Pictures and videos come later (step 5). Until then, the app shows them only
while you're online.

## 4. Open the app

In the project folder, run:

```powershell
flutter run -d windows
```

The first time takes a few minutes while it builds. Then the app window opens:

1. Under **New here?**, type a name in **Your name**, for example `Test`.
2. Click **Start learning**.
3. You're in. The menu on the left has **All grades**, **My grade**,
   **My progress**, **Update lessons**, **Virtual labs** and **Settings**.

Keep the terminal open while you use the app. Press `q` in it to close the app.

## 5. Download the pictures and videos (in the app)

1. In the left menu, click **Update lessons**.
2. The page says **New content is available**. Click **Download update**.
3. A progress bar shows how much is done. It's about 15 GB, so it can take
   hours. You can:
   - keep using the app, and the progress shows at the top of every page;
   - click **Pause** and later **Continue download**;
   - lose the internet or close the app: it carries on from where it stopped
     the next time it's online.
4. When it says **Update downloaded**, click **Close app**, then run
   `flutter run -d windows` again. The new content is installed as it opens.

The files go to `%APPDATA%\ZICTA\zedElearning Offline`. The installer build in
step 6 reuses them, so nothing is downloaded twice.

## 6. Export the installer (in the app)

1. In the left menu, click **Settings**.
2. Scroll to **Build an offline installer** and click **Build installer EXE**.
3. A save window opens. Choose a folder, for example a new folder on your
   Desktop called `zedElearning installer`, and click **Save**.
4. The button changes to **Building installer…** and the build's messages
   appear below it. **Stay on the Settings page** until it finishes, which
   takes about half an hour when step 5 is done.
5. It says **Installer built and saved to the selected location.** Open that
   folder. The files are listed in the table below.

**Or from a terminal**, with the same result (saved in `dist\`):

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\build_offline_package.ps1
```

Either way, the build checks the website for anything newer, downloads only
what's missing, checks every file, builds the app and packs the installer.

- **If it stops** (the internet cuts out or the computer turns off), run it
  again. It carries on and keeps what it already downloaded.
- **If you skipped step 5**, the build downloads the 15 GB itself. It just
  takes longer.

### Where the results are

| Folder | What's in it | Use it to |
|---|---|---|
| `dist\` (or the folder you chose in the app) | `zedElearningOfflineSetup.exe` plus `-1.bin` to `-7.bin` (14 GB in total) | **Copy to the flash drive.** Copy all the files together into one folder |
| `build\windows\x64\runner\Release\` | The ready-to-run app with all lessons, videos and labs | Run `zedelearning_offline.exe` straight from it, or copy the whole folder to another computer without installing |

## 7. Install on a learner's computer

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

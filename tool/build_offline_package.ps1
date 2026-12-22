param(
    [string] $WebsiteUrl = "https://elearningzambia.com",
    [string] $OutputDirectory = "dist",
    [string] $OutputFile = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$outputBaseFilename = "zedElearningOfflineSetup"
if ([string]::IsNullOrWhiteSpace($OutputFile)) {
    $outputPath = if ([System.IO.Path]::IsPathRooted($OutputDirectory)) {
        [System.IO.Path]::GetFullPath($OutputDirectory)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputDirectory))
    }
} else {
    $outputFilePath = if ([System.IO.Path]::IsPathRooted($OutputFile)) {
        [System.IO.Path]::GetFullPath($OutputFile)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputFile))
    }
    if ([System.IO.Path]::GetExtension($outputFilePath) -ne '.exe') {
        throw "Choose a filename ending in .exe: $outputFilePath"
    }
    $outputPath = [System.IO.Path]::GetDirectoryName($outputFilePath)
    $outputBaseFilename = [System.IO.Path]::GetFileNameWithoutExtension($outputFilePath)
}
$stagePath = $null

function Assert-UnderRoot([string] $Path, [string] $Root) {
    $fullPath = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar)
    $fullRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if (-not $fullPath.StartsWith($fullRoot, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw "Refusing to write outside the project folder: $fullPath"
    }
}

function Get-FileUrl([string] $Base, [string] $RelativePath) {
    if ([string]::IsNullOrWhiteSpace($RelativePath) -or $RelativePath.Contains('\') -or
        $RelativePath.StartsWith('/') -or ($RelativePath -split '/' | Where-Object { $_ -in '', '.', '..' })) {
        throw "The live manifest contains an unsafe path: $RelativePath"
    }
    $uri = [Uri]::new([Uri] $Base, $RelativePath)
    $origin = [Uri] $Base
    if ($uri.Scheme -ne 'https' -or $uri.Host -ne $origin.Host -or $uri.Port -ne $origin.Port) {
        throw "The live manifest points outside its HTTPS content host: $RelativePath"
    }
    return $uri.AbsoluteUri
}

function Receive-VerifiedFile([string] $Url, [string] $Path, [string] $Hash, [long] $Size) {
    if ($Hash -notmatch '^[a-fA-F0-9]{64}$' -or $Size -lt 0) {
        throw "The live manifest has an invalid checksum or size for $Path"
    }
    $parent = Split-Path -Parent $Path
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    $temporary = "$Path.part"
    if ((Test-Path -LiteralPath $Path) -and
        (Get-Item -LiteralPath $Path).Length -eq $Size -and
        (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Hash.ToUpperInvariant()) {
        Write-Host "Already downloaded and verified: $Path"
        return
    }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }

    $offset = if (Test-Path -LiteralPath $temporary) { (Get-Item -LiteralPath $temporary).Length } else { 0L }
    if ($offset -ge $Size) {
        if ($offset -eq $Size -and
            (Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash -eq $Hash.ToUpperInvariant()) {
            Move-Item -LiteralPath $temporary -Destination $Path -Force
            return
        }
        Remove-Item -LiteralPath $temporary -Force
        $offset = 0L
    }

    $request = [System.Net.HttpWebRequest]::Create($Url)
    $request.Method = 'GET'
    $request.Accept = 'application/octet-stream'
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 60000
    if ($offset -gt 0) {
        $request.AddRange([long] $offset)
        Write-Host "Resuming at byte $offset of $Size"
    }
    $response = $null
    $inputStream = $null
    $outputStream = $null
    try {
        $response = [System.Net.HttpWebResponse] $request.GetResponse()
        $isRange = $response.StatusCode -eq [System.Net.HttpStatusCode]::PartialContent
        if ($offset -gt 0 -and $isRange) {
            $contentRange = $response.Headers['Content-Range']
            if (-not $contentRange.StartsWith("bytes $offset-")) {
                throw "The server returned an invalid byte range for $Url"
            }
        } elseif ($isRange) {
            throw "The server returned partial content without a resume request for $Url"
        } else {
            # A server or proxy may ignore Range. Its 200 response starts at
            # byte zero, so overwrite the partial file using this response.
            $offset = 0L
        }

        $inputStream = $response.GetResponseStream()
        $outputStream = [System.IO.File]::Open(
            $temporary,
            [System.IO.FileMode]::OpenOrCreate,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None
        )
        if ($offset -eq 0) { $outputStream.SetLength(0) }
        else { [void] $outputStream.Seek(0, [System.IO.SeekOrigin]::End) }
        $inputStream.CopyTo($outputStream)
        $outputStream.Flush()
    } finally {
        if ($outputStream) { $outputStream.Dispose() }
        if ($inputStream) { $inputStream.Dispose() }
        if ($response) { $response.Dispose() }
    }

    $actualSize = (Get-Item -LiteralPath $temporary).Length
    if ($actualSize -ne $Size) {
        throw "The download is incomplete ($actualSize of $Size bytes). Retry to resume it: $Url"
    }
    $actualHash = (Get-FileHash -LiteralPath $temporary -Algorithm SHA256).Hash
    if ($actualSize -ne $Size -or $actualHash -ne $Hash.ToUpperInvariant()) {
        Remove-Item -LiteralPath $temporary -Force
        throw "Downloaded file failed verification: $Url"
    }
    Move-Item -LiteralPath $temporary -Destination $Path -Force
}

function Copy-VerifiedFile([string] $Source, [string] $Destination, [string] $Hash, [long] $Size) {
    if (Test-Path -LiteralPath $Destination) {
        $destinationItem = Get-Item -LiteralPath $Destination
        if ($destinationItem.Length -eq $Size -and
            (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash -eq $Hash.ToUpperInvariant()) {
            return $true
        }
    }
    if (-not (Test-Path -LiteralPath $Source)) { return $false }

    $sourceItem = Get-Item -LiteralPath $Source
    if ($sourceItem.Length -ne $Size -or
        (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash -ne $Hash.ToUpperInvariant()) {
        return $false
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
    return $true
}

# Builds of other versions that didn't finish, newest first. Live moves to a
# new version whenever content changes, and most files stay the same.
$earlierStages = @()
function Move-FromEarlierStage([string] $Relative, [string] $Destination, [string] $Hash, [long] $Size) {
    foreach ($stage in $script:earlierStages) {
        $source = Join-Path $stage ($Relative.Replace('/', '\'))
        if (-not (Test-Path -LiteralPath $source)) { continue }
        $item = Get-Item -LiteralPath $source
        if ($item.Length -ne $Size -or
            (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $Hash.ToUpperInvariant()) {
            continue
        }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
        Move-Item -LiteralPath $source -Destination $Destination -Force
        return $true
    }
    return $false
}

function Assert-SqliteDatabase([string] $Path) {
    $stream = [System.IO.File]::OpenRead($Path)
    try {
        $header = New-Object byte[] 16
        if ($stream.Read($header, 0, $header.Length) -ne 16 -or
            [System.Text.Encoding]::ASCII.GetString($header) -ne "SQLite format 3`0") {
            throw "The live server did not provide a valid SQLite lesson database."
        }
    } finally {
        $stream.Dispose()
    }
}

try {
    if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
        throw "Flutter is required. Install Flutter and reopen this tool."
    }
    $compiler = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if (-not $compiler) {
        $compilerCandidates = @(
            (Join-Path $env:ProgramFiles "Inno Setup 7\ISCC.exe"),
            (Join-Path $env:ProgramFiles "Inno Setup 6\ISCC.exe"),
            (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 7\ISCC.exe"),
            (Join-Path ${env:ProgramFiles(x86)} "Inno Setup 6\ISCC.exe")
        )
        foreach ($candidate in $compilerCandidates) {
            if (Test-Path -LiteralPath $candidate) {
                $compiler = Get-Item -LiteralPath $candidate
                break
            }
        }
    }
    if (-not $compiler) {
        throw "Inno Setup 6 or 7 is required to create the installable setup EXE. It is a developer tool and is not bundled with the app. Install it from https://jrsoftware.org/isdl.php, then reopen the app or terminal and retry."
    }
    $compilerPath = if ($compiler.Source) { $compiler.Source } else { $compiler.FullName }
    $versionLine = Select-String -Path (Join-Path $repoRoot "pubspec.yaml") -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
    if (-not $versionLine) { throw "Could not read the app version from pubspec.yaml." }
    $env:OFFLINE_APP_VERSION = $versionLine.Matches[0].Groups[1].Value

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $website = [Uri]::new($WebsiteUrl.TrimEnd('/'))
    if ($website.Scheme -ne 'https' -or [string]::IsNullOrWhiteSpace($website.Host) -or
        -not [string]::IsNullOrWhiteSpace($website.UserInfo) -or
        -not [string]::IsNullOrWhiteSpace($website.Query) -or
        -not [string]::IsNullOrWhiteSpace($website.Fragment) -or
        ($website.AbsolutePath -ne '' -and $website.AbsolutePath -ne '/')) {
        throw "Enter a secure website address only, such as https://elearningzambia.com."
    }
    $websiteRoot = $website.GetLeftPart([UriPartial]::Authority)
    $baseUri = $websiteRoot + '/api/offline/v1/'
    $manifestUrl = [Uri]::new([Uri] $baseUri, 'manifest.json')
    Write-Host "Reading the live content manifest from $manifestUrl..."
    $manifest = Invoke-RestMethod -Uri $manifestUrl -Method Get
    if ($manifest.format_version -ne 1 -or -not $manifest.version -or
        -not $manifest.database -or $null -eq $manifest.files) {
        throw "The live server returned an incomplete offline-content manifest."
    }
    $identityHasher = [System.Security.Cryptography.SHA256]::Create()
    try {
        $identityBytes = [System.Text.Encoding]::UTF8.GetBytes([string] $manifest.version)
        $identity = [BitConverter]::ToString($identityHasher.ComputeHash($identityBytes)).Replace('-', '').ToLowerInvariant()
    } finally {
        $identityHasher.Dispose()
    }
    $stagePath = Join-Path ([System.IO.Path]::GetTempPath()) ("zed-offline-" + $identity)
    New-Item -ItemType Directory -Force -Path $stagePath | Out-Null
    $stageVersion = Join-Path $stagePath 'manifest.version'
    if ((Test-Path -LiteralPath $stageVersion) -and
        ([System.IO.File]::ReadAllText($stageVersion) -ne [string] $manifest.version)) {
        Remove-Item -LiteralPath $stagePath -Recurse -Force
        New-Item -ItemType Directory -Force -Path $stagePath | Out-Null
    }
    [System.IO.File]::WriteAllText($stageVersion, [string] $manifest.version)
    $script:earlierStages = @(Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Directory -Filter 'zed-offline-*' |
        Where-Object { $_.FullName -ne (Get-Item -LiteralPath $stagePath).FullName } |
        Sort-Object LastWriteTime -Descending | ForEach-Object { $_.FullName })
    $databaseStage = Join-Path $stagePath "content.db"
    $dbUrl = Get-FileUrl $baseUri $manifest.database.path
    $appContentRoot = Join-Path $env:APPDATA "ZICTA\zedElearning Offline"
    $cachedDatabase = Join-Path $appContentRoot "content.db"
    if (Copy-VerifiedFile $cachedDatabase $databaseStage $manifest.database.sha256 ([long] $manifest.database.size)) {
        Write-Host "Reusing the verified lesson database already downloaded by the app."
    } else {
        Receive-VerifiedFile $dbUrl $databaseStage $manifest.database.sha256 ([long] $manifest.database.size)
    }
    Assert-SqliteDatabase $databaseStage

    foreach ($file in $manifest.files) {
        $relative = [string] $file.path
        if (-not ($relative.StartsWith('media/') -or $relative.StartsWith('labs/')) -or
            $relative.Contains('\') -or
            ($relative -split '/' | Where-Object { $_ -in '', '.', '..' })) {
            throw "The manifest includes a path outside media/ and labs/: $relative"
        }
        $destination = Join-Path $stagePath ($relative.Replace('/', '\'))
        $url = Get-FileUrl $baseUri ([string] $file.url)
        $cachedFile = Join-Path $appContentRoot ($relative.Replace('/', '\'))
        # The previous installer build's content (offline_media\..., offline_labs\...).
        $builtFile = Join-Path $repoRoot ('offline_' + $relative.Replace('/', '\'))
        if (Copy-VerifiedFile $cachedFile $destination $file.sha256 ([long] $file.size)) {
            Write-Host "Reusing verified downloaded content: $relative"
        } elseif (Copy-VerifiedFile $builtFile $destination $file.sha256 ([long] $file.size)) {
            Write-Host "Reusing verified content from the last installer build: $relative"
        } elseif (Copy-VerifiedFile (Join-Path $appContentRoot ('pending-content-update\' + $relative.Replace('/', '\'))) $destination $file.sha256 ([long] $file.size)) {
            Write-Host "Reusing verified content from the app's unfinished update: $relative"
        } elseif (Move-FromEarlierStage $relative $destination $file.sha256 ([long] $file.size)) {
            Write-Host "Reusing verified content from an earlier, unfinished build: $relative"
        } else {
            Write-Host "Downloading $relative"
            Receive-VerifiedFile $url $destination $file.sha256 ([long] $file.size)
        }
    }

    # Promote only the verified snapshot. These output folders are generated
    # content and are gitignored; learner data is stored elsewhere.
    $assetDb = Join-Path $repoRoot "assets\sqlite_db_files\sqlLiteElearning.db"
    Assert-UnderRoot $assetDb $repoRoot
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $assetDb) | Out-Null
    Move-Item -LiteralPath $databaseStage -Destination $assetDb -Force
    foreach ($area in @('media', 'labs')) {
        $destination = Join-Path $repoRoot ("offline_" + $area)
        $staged = Join-Path $stagePath $area
        Assert-UnderRoot $destination $repoRoot
        # Labs can be published separately because the bundle is large. Keep
        # the checked-in/generated local bundle when the live manifest omits it.
        if ($area -eq 'labs' -and -not (Test-Path -LiteralPath $staged) -and
            (Test-Path -LiteralPath $destination)) {
            Write-Host "Keeping the existing offline labs bundle (none published by the live server)."
            continue
        }
        if (Test-Path -LiteralPath $destination) {
            Remove-Item -LiteralPath $destination -Recurse -Force
        }
        if (Test-Path -LiteralPath $staged) {
            Move-Item -LiteralPath $staged -Destination $destination
        }
    }

    # The build copies content into the Release folder but never removes
    # files a release no longer has: start that content afresh.
    foreach ($area in @('media', 'labs')) {
        $old = Join-Path $repoRoot ("build\windows\x64\runner\Release\" + $area)
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
    }

    Write-Host "Restoring Flutter packages..."
    Push-Location $repoRoot
    try {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed." }
        flutter build windows --release "--dart-define=OFFLINE_WEBSITE_URL=$websiteRoot"
        if ($LASTEXITCODE -ne 0) { throw "Flutter Windows release build failed." }
    } finally {
        Pop-Location
    }

    $releaseDir = Join-Path $repoRoot "build\windows\x64\runner\Release"
    if (-not (Test-Path -LiteralPath (Join-Path $releaseDir "zedelearning_offline.exe"))) {
        throw "Flutter did not produce the expected Windows application."
    }
    # Tells the installed app what content it shipped with, so its first
    # update downloads only what changed instead of everything again.
    [System.IO.File]::WriteAllText(
        (Join-Path $releaseDir 'content-manifest.json'),
        ($manifest | ConvertTo-Json -Depth 20 -Compress),
        [System.Text.UTF8Encoding]::new($false))
    New-Item -ItemType Directory -Force -Path $outputPath | Out-Null
    $env:OFFLINE_OUTPUT_DIR = $outputPath
    $env:OFFLINE_OUTPUT_BASE_FILENAME = $outputBaseFilename
    $env:OFFLINE_RELEASE_DIR = $releaseDir
    $setupScript = Join-Path $PSScriptRoot "offline_installer.iss"
    & $compilerPath $setupScript
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed to create the installer." }
    if (Test-Path -LiteralPath $stagePath) {
        Remove-Item -LiteralPath $stagePath -Recurse -Force
    }
    foreach ($stage in $script:earlierStages) {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Host "Installer created in $outputPath"
} finally {
    # Keep manifest-scoped partial files after failure so the next build resumes.
}

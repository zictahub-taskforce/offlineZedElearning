param(
    [string] $WebsiteUrl = "https://elearningzambia.com"
)

$ErrorActionPreference = "Stop"

$website = [Uri]::new($WebsiteUrl.TrimEnd('/'))
if ($website.Scheme -ne 'https' -or [string]::IsNullOrWhiteSpace($website.Host) -or
    -not [string]::IsNullOrWhiteSpace($website.UserInfo) -or
    -not [string]::IsNullOrWhiteSpace($website.Query) -or
    -not [string]::IsNullOrWhiteSpace($website.Fragment) -or
    ($website.AbsolutePath -ne '' -and $website.AbsolutePath -ne '/')) {
    throw "Enter a secure website address only, such as https://elearningzambia.com."
}

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$websiteRoot = $website.GetLeftPart([UriPartial]::Authority)
$baseUri = $websiteRoot + '/api/offline/v1/'
$manifestUri = [Uri]::new([Uri] $baseUri, 'manifest.json')
Write-Host "Reading the live content manifest from $manifestUri..."
$manifest = Invoke-RestMethod -Uri $manifestUri -Method Get -TimeoutSec 30

if ($manifest.format_version -ne 1 -or [string]::IsNullOrWhiteSpace([string] $manifest.version) -or
    $null -eq $manifest.database) {
    throw "The live server returned an incomplete offline-content manifest."
}

$relativePath = [string] $manifest.database.path
$expectedHash = [string] $manifest.database.sha256
$expectedSize = [long] $manifest.database.size
if ([string]::IsNullOrWhiteSpace($relativePath) -or $relativePath.Contains('\') -or
    $relativePath.StartsWith('/') -or ($relativePath -split '/' | Where-Object { $_ -in '', '.', '..' })) {
    throw "The live manifest contains an unsafe database path."
}
if ($expectedHash -notmatch '^[a-fA-F0-9]{64}$' -or $expectedSize -lt 16) {
    throw "The live manifest has an invalid database checksum or size."
}

$databaseUri = [Uri]::new([Uri] $baseUri, $relativePath)
$origin = [Uri] $baseUri
if ($databaseUri.Scheme -ne 'https' -or $databaseUri.Host -ne $origin.Host -or
    $databaseUri.Port -ne $origin.Port) {
    throw "The live manifest points outside its HTTPS content host."
}

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$assetDirectory = Join-Path $repoRoot 'assets\sqlite_db_files'
$databasePath = Join-Path $assetDirectory 'sqlLiteElearning.db'
$temporaryPath = "$databasePath.part"
New-Item -ItemType Directory -Force -Path $assetDirectory | Out-Null

try {
    Write-Host "Downloading the published lesson database..."
    Invoke-WebRequest -Uri $databaseUri -Method Get -OutFile $temporaryPath -TimeoutSec 180

    $actualSize = (Get-Item -LiteralPath $temporaryPath).Length
    $actualHash = (Get-FileHash -LiteralPath $temporaryPath -Algorithm SHA256).Hash
    if ($actualSize -ne $expectedSize -or $actualHash -ne $expectedHash.ToUpperInvariant()) {
        throw "The downloaded lesson database failed size or SHA-256 verification."
    }

    $stream = [System.IO.File]::OpenRead($temporaryPath)
    try {
        $header = New-Object byte[] 16
        if ($stream.Read($header, 0, $header.Length) -ne 16 -or
            [System.Text.Encoding]::ASCII.GetString($header) -ne "SQLite format 3`0") {
            throw "The live server did not provide a valid SQLite lesson database."
        }
    } finally {
        $stream.Dispose()
    }

    Move-Item -LiteralPath $temporaryPath -Destination $databasePath -Force
    Write-Host "Verified lesson database installed at $databasePath"
} finally {
    if (Test-Path -LiteralPath $temporaryPath) {
        Remove-Item -LiteralPath $temporaryPath -Force
    }
}

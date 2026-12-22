param(
    [string] $BackendPath = (Join-Path $PSScriptRoot "..\..\..\MOE\elearning-v2-front-end")
)

$ErrorActionPreference = "Stop"
$backendRoot = (Resolve-Path $BackendPath).Path
foreach ($required in @('composer.json', 'routes/api.php', 'database')) {
    if (-not (Test-Path -LiteralPath (Join-Path $backendRoot $required))) {
        throw "Not a Laravel project: missing $required under $backendRoot"
    }
}

$copies = @(
    @{ Source = 'OfflineContentPublisher.php'; Target = 'app/Services/OfflineContentPublisher.php' },
    @{ Source = 'OfflineContentController.php'; Target = 'app/Http/Controllers/Api/OfflineContentController.php' },
    @{ Source = 'BuildOfflineContent.php'; Target = 'app/Console/Commands/BuildOfflineContent.php' },
    @{ Source = 'offline_schema.sql'; Target = 'database/offline_schema.sql' },
    # The lab list shared with the website's lab viewer. Library copies for
    # offline labs live in the web repo under resources/offline-labs/vendor.
    @{ Source = 'virtual_labs.php'; Target = 'config/virtual_labs.php' }
)
foreach ($item in $copies) {
    $destination = Join-Path $backendRoot $item.Target
    if (Test-Path -LiteralPath $destination) {
        throw "Refusing to overwrite an existing backend file: $destination"
    }
}

$routesPath = Join-Path $backendRoot 'routes/api.php'
$routes = [System.IO.File]::ReadAllText($routesPath)
if ($routes.Contains("offline/v1/manifest.json") -or $routes.Contains("prefix('offline/v1')")) {
    throw 'Offline content routes already exist. Review routes/api.php before installing.'
}

foreach ($item in $copies) {
    $source = Join-Path $PSScriptRoot $item.Source
    $destination = Join-Path $backendRoot $item.Target
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    Copy-Item -LiteralPath $source -Destination $destination
}

$routeSnippet = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'routes-snippet.php'))
$routeSnippet = $routeSnippet -replace '^\s*<\?php\s*', ''
$encoding = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($routesPath, $routes.TrimEnd() + "`r`n`r`n" + $routeSnippet, $encoding)

foreach ($path in @(
    (Join-Path $backendRoot 'app/Services/OfflineContentPublisher.php'),
    (Join-Path $backendRoot 'app/Http/Controllers/Api/OfflineContentController.php'),
    (Join-Path $backendRoot 'app/Console/Commands/BuildOfflineContent.php'),
    (Join-Path $backendRoot 'database/offline_schema.sql'),
    $routesPath
)) {
    if ($path.EndsWith('.php') -and (Get-Command php -ErrorAction SilentlyContinue)) {
        php -l $path
        if ($LASTEXITCODE -ne 0) { throw "PHP syntax check failed: $path" }
    }
}

Write-Host "Installed the offline content endpoint in $backendRoot"
Write-Host 'Next: run php artisan offline:publish-content, then serve /api/offline/v1/manifest.json over HTTPS.'

<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\OfflineContentPublisher;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\BinaryFileResponse;

final class OfflineContentController extends Controller
{
    public function manifest(OfflineContentPublisher $publisher): BinaryFileResponse
    {
        $directory = $publisher->currentDirectory();
        return response()->file($directory.'/manifest.json', [
            'Content-Type' => 'application/json; charset=utf-8',
            'Cache-Control' => 'no-cache, must-revalidate',
        ]);
    }

    public function file(string $version, string $path, OfflineContentPublisher $publisher): BinaryFileResponse
    {
        $directory = $publisher->directoryForVersion($version);
        abort_unless($directory, 404);
        $file = $publisher->resolveFile($directory, $path);
        abort_unless($file, 404);
        return response()->file($file, [
            'Cache-Control' => 'public, max-age=31536000, immutable',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }
}

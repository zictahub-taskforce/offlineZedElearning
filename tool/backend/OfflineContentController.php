<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\OfflineContentPublisher;
use Symfony\Component\HttpFoundation\BinaryFileResponse;

final class OfflineContentController extends Controller
{
    public function manifest(OfflineContentPublisher $publisher)
    {
        $directory = $publisher->publishedDirectory();
        if (! $directory) {
            return response()->json([
                'message' => 'Offline lessons have not been prepared yet. An administrator must build the offline content package first.',
            ], 503, ['Retry-After' => '300']);
        }

        $manifest = json_decode(file_get_contents($directory.'/manifest.json'), true, 512, JSON_THROW_ON_ERROR);
        // Upgrade transport for existing packages too. Content fingerprints and
        // local filenames stay unchanged; no expensive rebuild is necessary.
        foreach ($manifest['files'] as &$file) {
            $file['url'] = 'files/'.$manifest['version'].'/raw/'.bin2hex($file['path']);
        }
        unset($file);

        return response()->json($manifest, 200, [
            'Cache-Control' => 'private, no-store, no-cache, must-revalidate, no-transform',
        ]);
    }

    public function raw(string $version, string $token, OfflineContentPublisher $publisher): BinaryFileResponse
    {
        // Opaque URLs have no image extension for CDN image optimizers to match.
        abort_unless(strlen($token) <= 8192 && strlen($token) % 2 === 0 && ctype_xdigit($token), 404);

        return $this->file($version, hex2bin($token), $publisher);
    }

    public function file(string $version, string $path, OfflineContentPublisher $publisher): BinaryFileResponse
    {
        $directory = $publisher->directoryForVersion($version);
        abort_unless($directory, 404);
        $file = $publisher->resolveFile($directory, $path);
        abort_unless($file, 404);
        @set_time_limit(0);

        // Offline assets must retain their exact size/hash. A CDN may optimize
        // an image even on a cache MISS. Preserve ranges on the original bytes.
        return response()->file($file, [
            'Content-Type' => 'application/octet-stream',
            'Content-Disposition' => 'attachment; filename="offline-content.bin"',
            'Cache-Control' => 'public, max-age=31536000, immutable, no-transform',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }
}

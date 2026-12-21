// Offline zedElearning bundle: content-only and safe for public download.
Route::prefix('offline/v1')->group(function () {
    Route::get('/manifest.json', [\App\Http\Controllers\Api\OfflineContentController::class, 'manifest']);
    Route::get('/files/{version}/raw/{token}', [\App\Http\Controllers\Api\OfflineContentController::class, 'raw'])->where('token', '[a-f0-9]+');
    Route::get('/files/{version}/{path}', [\App\Http\Controllers\Api\OfflineContentController::class, 'file'])
        ->where('path', '.*');
});

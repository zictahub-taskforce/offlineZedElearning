<?php

namespace App\Console\Commands;

use App\Services\OfflineContentPublisher;
use Illuminate\Console\Command;

final class BuildOfflineContent extends Command
{
    protected $signature = 'offline:publish-content';
    protected $description = 'Build and publish a privacy-safe offline lesson snapshot';

    public function handle(OfflineContentPublisher $publisher): int
    {
        $this->info('Publishing offline curriculum content...');
        $publisher->clearFinishedBuild();
        $directory = $publisher->currentDirectory();
        $manifest = json_decode(file_get_contents($directory.'/manifest.json'), true);
        $this->info('Version: '.$manifest['version']);
        $this->info('Media and lab files: '.count($manifest['files']));
        $this->info('Database size: '.number_format($manifest['database']['size']).' bytes');
        $this->info('Snapshot: '.$directory);
        return self::SUCCESS;
    }
}

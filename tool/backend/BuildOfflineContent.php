<?php

namespace App\Console\Commands;

use App\Services\OfflineContentPublisher;
use App\Services\OfflineContentBuildManager;
use Illuminate\Console\Command;

final class BuildOfflineContent extends Command
{
    protected $signature = 'offline:publish-content';
    protected $description = 'Build and publish a privacy-safe offline lesson snapshot';

    public function handle(OfflineContentBuildManager $builder, OfflineContentPublisher $publisher): int
    {
        $this->info('Publishing offline curriculum content...');
        $publication = $builder->runToEnd() ?? $builder->buildNow();
        if ($publication->status !== 'succeeded') {
            $this->error($publication->error ?: 'The offline content package did not finish.');
            return self::FAILURE;
        }
        $directory = $publisher->publishedDirectory();
        if (!$directory) {
            $this->error('The offline content package was built but could not be found.');
            return self::FAILURE;
        }
        $manifest = json_decode(file_get_contents($directory.'/manifest.json'), true);
        $this->info('Version: '.$manifest['version']);
        $this->info('Media and lab files: '.count($manifest['files']));
        $this->info('Unavailable media omitted: '.count($manifest['omitted_files'] ?? []));
        $this->info('Database size: '.number_format($manifest['database']['size']).' bytes');
        $this->info('Snapshot: '.$directory);
        return self::SUCCESS;
    }
}

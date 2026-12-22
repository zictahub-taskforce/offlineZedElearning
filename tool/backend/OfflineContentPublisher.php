<?php

namespace App\Services;

use DOMDocument;
use DOMElement;
use DOMNode;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use PDO;
use RuntimeException;

/** Builds privacy-safe SQLite snapshots for the offline Windows app. */
final class OfflineContentPublisher
{
    // Bump when bundle layout or file resolution changes, to invalidate older immutable bundles.
    private const BUNDLE_REVISION = 7; // 6: virtual labs; 7: repaired double-escaped image addresses

    private ?array $labSettings = null;

    private const TABLES = [
        'grades', 'subjects', 'syllabi', 'topics', 'subtopics', 'outcomes',
        'lessons', 'lesson_phase_types', 'lesson_phases', 'texts', 'lesson_texts',
        'media', 'lesson_files', 'assessments', 'lesson_assessments', 'questions',
    ];

    private const KEYS = [
        'grades' => 'grade_id', 'subjects' => 'subject_id', 'syllabi' => 'syllabus_id',
        'topics' => 'topic_id', 'subtopics' => 'subtopic_id', 'outcomes' => 'outcome_id',
        'lessons' => 'lesson_id', 'lesson_phase_types' => 'lesson_phase_type_id',
        'lesson_phases' => 'lesson_phase_id', 'texts' => 'text_id',
        'lesson_texts' => 'lesson_text_id', 'media' => 'media_id',
        'lesson_files' => 'lesson_file_id', 'assessments' => 'assessment_id',
        'lesson_assessments' => 'lesson_assessment_id', 'questions' => 'question_id',
    ];

    private const QUESTION_ALIASES = [
        'multiple-choice' => 'multiplechoice',
        'true_or_false' => 'trueorfalse', 'true/false' => 'trueorfalse', 'true-false' => 'trueorfalse',
        'check_list' => 'checklist', 'multi_select' => 'checklist', 'multiple-select' => 'checklist',
        'drag_and_drop' => 'draganddrop', 'dragdrop' => 'draganddrop',
        'multiple_choice' => 'multiplechoice', 'single' => 'multiplechoice',
        'true_false' => 'trueorfalse', 'short_answer' => 'shortanswer',
        'text' => 'shortanswer', 'multiple_select' => 'checklist',
        'fillintheblank' => 'fillintheblanksnew',
        'fill_in_the_blank' => 'fillintheblanksnew',
        'fill_in_blanks_new' => 'fillintheblanksnew',
    ];

    private string $root;
    private array $fileHashCache = [];
    private ?array $mediaBasenameIndex = null;
    private array $omittedFiles = [];

    public function __construct()
    {
        $this->root = storage_path('app/private/offline-content');
    }

    /** Time a web request may spend building before it hands back to the page. */
    public const STEP_SECONDS = 20.0;

    private const PHASES = [
        // phase => [label shown to admins, share of the progress bar]
        'schema' => ['Preparing', 1],
        'copy' => ['Copying lessons and questions', 24],
        'prune' => ['Removing unpublished content', 2],
        'clean' => ['Tidying lesson text', 14],
        'questions' => ['Preparing questions', 4],
        'verify' => ['Checking for private data', 2],
        'collect' => ['Listing pictures, videos and labs', 2],
        'hash' => ['Fingerprinting pictures and videos', 47],
        'compress' => ['Compressing the lesson database', 3],
        'publish' => ['Publishing', 1],
    ];

    private const COPY_ROWS = 500;

    /** Lesson texts can embed megabytes of pictures each, so fewer at a time. */
    private const HEAVY_TABLES = ['texts' => 40, 'media' => 200, 'questions' => 200];
    private const CLEAN_ROWS = 40;

    /** Columns that may name a picture, video or document. */
    private const MEDIA_COLUMNS = [
        'media' => ['media_url', 'media_url_480p', 'media_description'],
        'texts' => ['text_content', 'images', 'main_image', 'selections', 'practical_activity_tip'],
        'questions' => ['question_text', 'options', 'correct_answer', 'words', 'answers', 'images', 'main_image', 'hint', 'selections'],
        'assessments' => ['assessment_description'],
        'lesson_phases' => ['tip'],
    ];

    private const HTML_COLUMNS = [
        ['texts', 'text_id', 'text_content'], ['media', 'media_id', 'media_description'],
        ['lesson_phases', 'lesson_phase_id', 'tip'], ['questions', 'question_id', 'question_text'],
    ];

    /**
     * Builds the package to the end in this process: for the queue worker and
     * the artisan command, which have no time limit.
     */
    public function currentDirectory(): string
    {
        do {
            $progress = $this->step(60.0);
            if ($progress['busy']) sleep(2);
        } while (!$progress['finished']);

        return $this->publishedDirectory()
            ?? throw new RuntimeException('The offline package was built but could not be found.');
    }

    /**
     * Does up to $seconds of building, saves where it got to, and returns the
     * progress. Call it again until `finished`. Safe to stop at any point:
     * a later call carries on, in this request or another.
     */
    public function step(float $seconds = self::STEP_SECONDS): array
    {
        if (!extension_loaded('pdo_sqlite')) {
            throw new RuntimeException('The server needs PHP pdo_sqlite to publish offline lessons.');
        }
        $this->ensureRoot();
        $lock = fopen($this->root.'/.build.lock', 'c');
        if (!$lock || !flock($lock, LOCK_EX | LOCK_NB)) {
            if ($lock) fclose($lock);
            // Another request is building right now.
            return ['busy' => true] + $this->progress();
        }
        @set_time_limit((int) ceil($seconds) + 60);

        try {
            $state = $this->loadState() ?? $this->startBuild();
            $this->loadHashCache();
            $deadline = microtime(true) + $seconds;
            // Always make some progress, however small the time allowed.
            $first = true;
            while ($state['phase'] !== 'done' && ($first || microtime(true) < $deadline)) {
                $first = false;
                $state = $this->runUnit($state);
                $this->saveState($state);
            }
            $this->saveHashCache();

            return ['busy' => false] + $this->progress($state);
        } catch (\Throwable $error) {
            $this->discardBuild();
            throw $error;
        } finally {
            flock($lock, LOCK_UN);
            fclose($lock);
        }
    }

    /** Where the build is up to, for the admin page. */
    public function progress(?array $state = null): array
    {
        $state ??= $this->loadState();
        if (!$state) {
            return ['busy' => false, 'finished' => false, 'started' => false,
                'phase' => null, 'label' => null, 'percent' => 0, 'detail' => null];
        }
        if ($state['phase'] === 'done') {
            return ['busy' => false, 'finished' => true, 'started' => true, 'phase' => 'done',
                'label' => 'Ready for offline downloads', 'percent' => 100, 'detail' => null,
                'version' => $state['version'], 'file_count' => $state['file_count'] ?? 0,
                'omitted_file_count' => $state['omitted_file_count'] ?? 0,
                'lab_file_count' => $state['lab_file_count'] ?? null,
                'database_bytes' => $state['database_bytes'] ?? 0];
        }

        $done = 0;
        foreach (self::PHASES as $phase => [, $weight]) {
            if ($phase === $state['phase']) break;
            $done += $weight;
        }
        [$label, $weight] = self::PHASES[$state['phase']];
        $within = match ($state['phase']) {
            'copy' => ($state['table'] ?? 0) / count(self::TABLES),
            'clean' => ($state['column'] ?? 0) / count(self::HTML_COLUMNS),
            'hash' => ($state['total'] ?? 0) > 0 ? ($state['hashed'] ?? 0) / $state['total'] : 0,
            default => 0,
        };
        $detail = match ($state['phase']) {
            'copy' => self::TABLES[$state['table']] ?? null,
            'hash' => ($state['hashed'] ?? 0).' of '.($state['total'] ?? 0).' files',
            default => null,
        };

        return ['busy' => false, 'finished' => false, 'started' => true, 'phase' => $state['phase'],
            'label' => $label, 'percent' => (int) floor($done + $weight * $within), 'detail' => $detail];
    }

    /** Throws away a half-finished build. Fingerprints already worked out are kept. */
    public function discardBuild(): void
    {
        $this->sqliteConnection = null; // release the file before deleting it
        $state = $this->loadState();
        if ($state && isset($state['temp']) && $state['phase'] !== 'done') {
            $this->removeTree($this->root.'/'.$state['temp']);
        }
        @unlink($this->statePath());
    }

    private function startBuild(): array
    {
        $version = $this->fingerprint();
        if (is_file($this->root.'/'.$version.'/manifest.json')) {
            // Nothing changed since the last build: republish it.
            $this->writePointer($version);
            $manifest = json_decode((string) file_get_contents($this->root.'/'.$version.'/manifest.json'), true);

            return ['version' => $version, 'phase' => 'done',
                'file_count' => count($manifest['files'] ?? []),
                'omitted_file_count' => count($manifest['omitted_files'] ?? []),
                'lab_file_count' => $this->labFileCount($manifest['files'] ?? []),
                'database_bytes' => $manifest['database']['size'] ?? 0];
        }
        $temp = '.building-'.bin2hex(random_bytes(8));
        mkdir($this->root.'/'.$temp, 0775, true);

        return ['version' => $version, 'temp' => $temp, 'phase' => 'schema'];
    }

    private function runUnit(array $state): array
    {
        $dir = $this->root.'/'.($state['temp'] ?? '');

        switch ($state['phase']) {
            case 'schema':
                $schemaPath = database_path('offline_schema.sql');
                if (!is_file($schemaPath)) {
                    throw new RuntimeException('The offline SQLite schema has not been installed.');
                }
                @unlink($dir.'/content.db');
                $db = $this->sqlite($dir);
                $db->exec(file_get_contents($schemaPath));

                return [...$state, 'phase' => 'copy', 'table' => 0, 'after' => null];

            case 'copy':
                $table = self::TABLES[$state['table']];
                $last = $this->copyRows($this->sqlite($dir), $table, $state['after']);
                if ($last !== null) return [...$state, 'after' => $last];
                $next = $state['table'] + 1;

                return $next < count(self::TABLES)
                    ? [...$state, 'table' => $next, 'after' => null]
                    : [...$state, 'phase' => 'prune'];

            case 'prune':
                $db = $this->sqlite($dir);
                foreach ($this->pruneQueries() as $query) $db->exec($query);
                $db->exec("UPDATE media SET media_url = 'mediafiles/' || media_url WHERE media_url <> '' AND instr(media_url, '/') = 0");
                $db->exec("UPDATE media SET media_url_480p = 'mediafiles/' || media_url_480p WHERE media_url_480p <> '' AND instr(media_url_480p, '/') = 0");
                $db->exec("UPDATE media SET media_url = media_url_480p WHERE media_type LIKE 'video/%' AND media_url_480p <> ''");

                return [...$state, 'phase' => 'clean', 'column' => 0, 'after' => 0];

            case 'clean':
                [$table, $key, $column] = self::HTML_COLUMNS[$state['column']];
                $db = $this->sqlite($dir);
                $select = $db->prepare("SELECT `$key`, `$column` FROM `$table` WHERE `$key` > ? AND `$column` LIKE '%<%' ORDER BY `$key` LIMIT ".self::CLEAN_ROWS);
                $select->execute([$state['after']]);
                $rows = $select->fetchAll(PDO::FETCH_NUM);
                $update = $db->prepare("UPDATE `$table` SET `$column` = ? WHERE `$key` = ?");
                $db->beginTransaction();
                foreach ($rows as [$id, $html]) $update->execute([$this->cleanHtml($html), $id]);
                $db->commit();
                if (count($rows) === self::CLEAN_ROWS) return [...$state, 'after' => end($rows)[0]];
                $next = $state['column'] + 1;

                return $next < count(self::HTML_COLUMNS)
                    ? [...$state, 'column' => $next, 'after' => 0]
                    : [...$state, 'phase' => 'questions', 'after' => 0];

            case 'questions':
                $last = $this->normalizeQuestions($this->sqlite($dir), $state['after']);

                return $last === null
                    ? [...$state, 'phase' => 'verify']
                    : [...$state, 'after' => $last];

            case 'verify':
                $db = $this->sqlite($dir);
                foreach (['users', 'answers', 'lesson_progress'] as $private) {
                    if ((int) $db->query("SELECT COUNT(*) FROM `$private`")->fetchColumn() !== 0) {
                        throw new RuntimeException('Private learner records appeared in the offline database.');
                    }
                }
                $db->exec('PRAGMA optimize');
                $db->exec('VACUUM');

                return [...$state, 'phase' => 'collect'];

            case 'collect':
                $files = $this->collectFiles($dir);
                file_put_contents($dir.'/files.pending.json', json_encode($files, JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
                file_put_contents($dir.'/files.omitted.json', json_encode($this->omittedFiles, JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
                file_put_contents($dir.'/files.hashed.jsonl', '');

                return [...$state, 'phase' => 'hash', 'hashed' => 0, 'total' => count($files)];

            case 'hash':
                if ($state['hashed'] >= $state['total']) return [...$state, 'phase' => 'compress'];
                $pending = $this->pendingFiles($dir);
                $file = $pending[$state['hashed']];
                $target = $dir.'/'.str_replace('/', DIRECTORY_SEPARATOR, $file['path']);
                $targetDirectory = dirname($target);
                if (!is_dir($targetDirectory) && !mkdir($targetDirectory, 0775, true) && !is_dir($targetDirectory)) {
                    throw new RuntimeException('Could not create an offline media folder.');
                }
                if (!copy($file['source'], $target)) {
                    throw new RuntimeException('Could not copy an offline media file.');
                }
                file_put_contents($dir.'/files.hashed.jsonl', json_encode([
                    'path' => $file['path'],
                    'size' => filesize($target),
                    'sha256' => hash_file('sha256', $target),
                ], JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR)."\n", FILE_APPEND | LOCK_EX);

                return [...$state, 'hashed' => $state['hashed'] + 1];

            case 'compress':
                $this->sqliteConnection = null;
                $this->gzip($dir.'/content.db', $dir.'/content.db.gz');

                return [...$state, 'phase' => 'publish'];

            case 'publish':
                return $this->publish($state, $dir);
        }

        throw new RuntimeException('Unknown build step: '.$state['phase']);
    }

    private function publish(array $state, string $dir): array
    {
        $version = $state['version'];
        $files = [];
        $omitted = is_file($dir.'/files.omitted.json')
            ? (json_decode((string) file_get_contents($dir.'/files.omitted.json'), true) ?: []) : [];
        $map = [];
        foreach (file($dir.'/files.hashed.jsonl', FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: [] as $line) {
            $file = json_decode($line, true, 512, JSON_THROW_ON_ERROR);
            if (isset($map[$file['path']])) continue; // a step was retried after writing its line
            $map[$file['path']] = $file['path'];
            $files[] = ['path' => $file['path'], 'size' => $file['size'], 'sha256' => $file['sha256'],
                'url' => 'files/'.$version.'/'.$file['path']];
        }
        usort($files, fn ($a, $b) => strcmp($a['path'], $b['path']));

        $manifest = [
            'format_version' => 1,
            'version' => $version,
            'database' => [
                'path' => 'files/'.$version.'/content.db',
                'size' => filesize($dir.'/content.db'),
                'sha256' => hash_file('sha256', $dir.'/content.db'),
            ],
            // Smaller to download; apps that know it use it and check the result
            // against `database`.
            'database_gzip' => [
                'path' => 'files/'.$version.'/content.db.gz',
                'size' => filesize($dir.'/content.db.gz'),
                'sha256' => hash_file('sha256', $dir.'/content.db.gz'),
            ],
            'files' => $files,
            // Missing optional media does not make the rest of the package unusable.
            // Keep a record so a content editor can repair it later.
            'omitted_files' => $omitted,
        ];
        file_put_contents($dir.'/files.json', json_encode($map, JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
        file_put_contents($dir.'/manifest.json', json_encode($manifest, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR));
        $this->removeTree($dir.'/.generated');
        @unlink($dir.'/files.pending.json');
        @unlink($dir.'/files.omitted.json');
        @unlink($dir.'/files.hashed.jsonl');

        $directory = $this->root.'/'.$version;
        if (is_dir($directory)) {
            $this->removeTree($dir); // the same version was published meanwhile
        } elseif (!rename($dir, $directory)) {
            throw new RuntimeException('Could not publish the offline content package.');
        }
        $this->writePointer($version);
        $this->pruneOldBundles($directory);

        return ['version' => $version, 'phase' => 'done', 'file_count' => count($files),
            'omitted_file_count' => count($omitted),
            'lab_file_count' => $this->labFileCount($files),
            'database_bytes' => $manifest['database']['size']];
    }

    /**
     * What the next build will find for the virtual labs, for the admin page:
     * where the lab pages are and how many labs are ready, or where it looked.
     */
    public function labReport(): array
    {
        $settings = $this->labSettings();
        $relative = fn (string $path) => ltrim(str_replace([base_path(), '\\'], ['', '/'], $path), '/');
        $found = 0;
        foreach ($settings['labs'] as $labs) {
            foreach ($labs as $lab) {
                if ($settings['source'] !== '' && is_file($settings['source'].'/'.($lab['htmlFile'] ?? ''))) $found++;
            }
        }
        $listed = array_sum(array_map('count', $settings['labs']));

        return [
            'listed' => $listed,
            'found' => $found,
            'folder' => $settings['source'] !== '' ? $relative($settings['source']) : null,
            'looked_in' => array_map($relative, [public_path('public_html'), base_path('public/public_html'), base_path('public_html')]),
            'libraries' => $settings['vendor'] !== '',
        ];
    }

    /** How many of the package's files belong to the virtual labs. */
    private function labFileCount(array $files): int
    {
        return count(array_filter($files, fn ($file) => str_starts_with((string) ($file['path'] ?? ''), 'labs/')));
    }

    /**
     * The virtual labs settings. Reads config/virtual_labs.php directly when
     * the server's cached configuration predates it (a cache made before the
     * file existed has no labs, which would quietly leave them out), and finds
     * the lab pages wherever the server keeps the public folder.
     */
    private function labSettings(): array
    {
        if ($this->labSettings !== null) return $this->labSettings;
        $settings = config('virtual_labs');
        if (!is_array($settings) || empty($settings['labs'])) {
            $file = config_path('virtual_labs.php');
            $settings = is_file($file) ? (require $file) : [];
        }
        $pick = function (array $candidates): string {
            foreach ($candidates as $candidate) {
                if (is_string($candidate) && $candidate !== '' && is_dir($candidate)) return $candidate;
            }
            return '';
        };
        $settings['source'] = $pick([$settings['source'] ?? null, public_path('public_html'),
            base_path('public/public_html'), base_path('public_html')]);
        $settings['vendor'] = $pick([$settings['vendor'] ?? null, resource_path('offline-labs/vendor')]);
        $settings['labs'] = (array) ($settings['labs'] ?? []);
        $settings['subject_names'] = (array) ($settings['subject_names'] ?? []);

        return $this->labSettings = $settings;
    }

    /** Copies the next rows of $table after key $after. Returns the last key, or null when the table is done. */
    private function copyRows(PDO $db, string $table, mixed $after): mixed
    {
        $sqliteColumns = array_column($db->query('PRAGMA table_info(`'.$table.'`)')->fetchAll(PDO::FETCH_ASSOC), 'name');
        $sourceColumns = Schema::getColumnListing($table);
        $columns = array_values(array_intersect($sqliteColumns, $sourceColumns));
        if (!$columns) return null;
        $key = self::KEYS[$table];

        $batch = self::HEAVY_TABLES[$table] ?? self::COPY_ROWS;
        $query = DB::table($table)->select($columns)->orderBy($key)->limit($batch);
        if ($after !== null) $query->where($key, '>', $after);
        if (in_array('deleted_at', $sourceColumns, true)) $query->whereNull('deleted_at');
        if ($table === 'lessons') $query->where('status', 3);
        $rows = $query->get();

        $quoted = implode(',', array_map(fn ($column) => '`'.$column.'`', $columns));
        $marks = implode(',', array_fill(0, count($columns), '?'));
        // OR REPLACE: a step cut off after inserting but before saving its place is simply redone.
        $insert = $db->prepare("INSERT OR REPLACE INTO `$table` ($quoted) VALUES ($marks)");
        $db->beginTransaction();
        foreach ($rows as $row) {
            $insert->execute(array_map(
                fn ($column) => $column === 'user_id' && in_array($table, ['lessons', 'texts', 'media', 'assessments'], true)
                    ? 0 : $row->$column,
                $columns
            ));
        }
        $db->commit();

        return $rows->count() === $batch ? $rows->last()->$key : null;
    }

    private ?PDO $sqliteConnection = null;
    private ?string $sqlitePath = null;

    private function sqlite(string $dir): PDO
    {
        $path = $dir.'/content.db';
        if ($this->sqliteConnection && $this->sqlitePath === $path) return $this->sqliteConnection;
        $db = new PDO('sqlite:'.$path);
        $db->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $db->exec('PRAGMA journal_mode=DELETE');
        $this->sqlitePath = $path;

        return $this->sqliteConnection = $db;
    }

    private function gzip(string $source, string $target): void
    {
        $in = fopen($source, 'rb');
        $out = gzopen($target, 'wb9');
        if (!$in || !$out) throw new RuntimeException('Could not compress the lesson database.');
        while (!feof($in)) gzwrite($out, fread($in, 1 << 20));
        fclose($in);
        gzclose($out);
    }

    private function pendingFiles(string $dir): array
    {
        static $cache = [];

        return $cache[$dir] ??= json_decode((string) file_get_contents($dir.'/files.pending.json'), true, 512, JSON_THROW_ON_ERROR);
    }

    private function fileHash(string $source): string
    {
        $key = realpath($source) ?: $source;
        $metadata = ['size' => filesize($source), 'mtime' => filemtime($source)];
        $cached = $this->fileHashCache[$key] ?? null;
        if (is_array($cached) && $cached['size'] === $metadata['size'] && $cached['mtime'] === $metadata['mtime']) {
            return $cached['sha256'];
        }
        $hash = hash_file('sha256', $source);
        $this->fileHashCache[$key] = $metadata + ['sha256' => $hash];

        return $hash;
    }

    private function loadHashCache(): void
    {
        $path = $this->root.'/file-hashes.json';
        $cache = is_file($path) ? json_decode((string) file_get_contents($path), true) : null;
        $this->fileHashCache = is_array($cache) ? $cache : [];
    }

    private function saveHashCache(): void
    {
        $path = $this->root.'/file-hashes.json';
        file_put_contents($path.'.tmp', json_encode($this->fileHashCache, JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
        rename($path.'.tmp', $path);
    }

    private function statePath(): string
    {
        return $this->root.'/build-state.json';
    }

    private function loadState(): ?array
    {
        $path = $this->statePath();
        if (!is_file($path)) return null;
        $state = json_decode((string) file_get_contents($path), true);

        return is_array($state) && isset($state['phase'], $state['version']) ? $state : null;
    }

    private function saveState(array $state): void
    {
        // Write then rename, so a request killed mid-write never leaves half a file.
        file_put_contents($this->statePath().'.tmp', json_encode($state, JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR));
        rename($this->statePath().'.tmp', $this->statePath());
    }

    /** A finished build's state is cleared so the next "Build now" starts fresh. */
    public function clearFinishedBuild(): void
    {
        if (($this->loadState()['phase'] ?? null) === 'done') @unlink($this->statePath());
    }

    private function writePointer(string $version): void
    {
        $pointer = json_encode(['version' => $version, 'published_at' => now()->toIso8601String()],
            JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
        if (file_put_contents($this->root.'/current-version.json', $pointer, LOCK_EX) === false) {
            throw new RuntimeException('Could not update the current offline content version.');
        }
    }

    private function ensureRoot(): void
    {
        if (!is_dir($this->root) && !mkdir($this->root, 0775, true) && !is_dir($this->root)) {
            throw new RuntimeException('Could not create the private offline-content folder.');
        }
    }


    /** Return the last completed snapshot without building one in a web request. */
    public function publishedDirectory(): ?string
    {
        if (!is_dir($this->root)) return null;

        $pointerPath = $this->root.'/current-version.json';
        if (is_file($pointerPath)) {
            $pointer = json_decode((string) file_get_contents($pointerPath), true);
            $directory = is_array($pointer) && is_string($pointer['version'] ?? null)
                ? $this->directoryForVersion($pointer['version'])
                : null;
            if ($directory) return $directory;
        }

        // Backward compatibility with bundles created before the pointer file existed.
        $manifests = glob($this->root.'/*/manifest.json') ?: [];
        usort($manifests, fn ($a, $b) => filemtime($b) <=> filemtime($a));
        foreach ($manifests as $manifestPath) {
            $manifest = json_decode((string) file_get_contents($manifestPath), true);
            $directory = is_array($manifest) && is_string($manifest['version'] ?? null)
                ? $this->directoryForVersion($manifest['version'])
                : null;
            if ($directory) return $directory;
        }

        return null;
    }

    /** Route keys map only to files referenced by the exported content. */
    public function resolveFile(string $directory, string $routePath): ?string
    {
        if ($routePath === 'content.db' || $routePath === 'content.db.gz') {
            return is_file($directory.'/'.$routePath) ? $directory.'/'.$routePath : null;
        }
        if (str_contains($routePath, '\\') || str_contains($routePath, '..')) {
            return null;
        }
        $mapPath = $directory.'/files.json';
        if (!is_file($mapPath)) return null;
        $map = json_decode(file_get_contents($mapPath), true);
        $mapped = is_array($map) ? ($map[$routePath] ?? null) : null;
        if (!is_string($mapped)) return null;
        // New bundles map to immutable files inside their versioned directory.
        // Keep serving absolute paths from pre-snapshot bundles during rollout.
        $file = str_starts_with($mapped, DIRECTORY_SEPARATOR) ? $mapped : $directory.'/'.$mapped;

        return is_file($file) ? $file : null;
    }

    public function directoryForVersion(string $version): ?string
    {
        if (!preg_match('/^[a-f0-9]{64}$/', $version)) return null;
        $directory = $this->root.'/'.$version;
        return is_file($directory.'/manifest.json') ? $directory : null;
    }

    private function fingerprint(): string
    {
        $state = ['bundle_revision' => self::BUNDLE_REVISION];
        foreach (self::TABLES as $table) {
            $state[$table] = DB::table($table)
                ->selectRaw('COUNT(*) AS row_count, MAX(updated_at) AS newest')
                ->first();
        }
        // Media paths are referenced by the exported lesson database. Include
        // their file metadata so replacing a file at the same URL creates a
        // new immutable bundle version.
        $mediaFiles = [];
        $mediaRoots = [
            'storage/uploads' => storage_path('app/public/uploads'),
            'storage/practicalactivities' => storage_path('app/public/practicalactivities'),
            'storage/mediafiles' => storage_path('app/public/mediafiles'),
            'public/uploads' => public_path('uploads'),
            'public/mediafiles' => public_path('mediafiles'),
            'public-storage/uploads' => public_path('storage/uploads'),
            'public-storage/mediafiles' => public_path('storage/mediafiles'),
        ];
        foreach ($mediaRoots as $label => $root) {
            if (!is_dir($root)) continue;
            $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($root, \FilesystemIterator::SKIP_DOTS));
            foreach ($iterator as $file) {
                if (!$file->isFile()) continue;
                $relative = str_replace(DIRECTORY_SEPARATOR, '/', substr($file->getPathname(), strlen($root) + 1));
                $mediaFiles[$label.'/'.$relative] = [$file->getSize(), $file->getMTime()];
            }
        }
        ksort($mediaFiles);
        $state['media_files'] = $mediaFiles;
        // A changed lab, library copy or lab list makes a new version too.
        $labs = $this->labSettings();
        $state['lab_list'] = $labs['labs'];
        foreach (['labs' => $labs['source'], 'lab_vendor' => $labs['vendor']] as $label => $root) {
            $files = [];
            foreach ($this->filesUnder((string) $root) as $relative => $path) {
                $files[$relative] = [filesize($path), filemtime($path)];
            }
            $state[$label] = $files;
        }
        return hash('sha256', json_encode($state, JSON_THROW_ON_ERROR));
    }



    private function pruneQueries(): array
    {
        $tables = self::TABLES;
        $queries = array_map(fn ($table) => "DELETE FROM `$table` WHERE deleted_at IS NOT NULL", $tables);
        return array_merge($queries, [
            'DELETE FROM lessons WHERE status <> 3',
            'DELETE FROM syllabi WHERE grade_id NOT IN (SELECT grade_id FROM grades) OR subject_id NOT IN (SELECT subject_id FROM subjects)',
            'DELETE FROM topics WHERE syllabus_id NOT IN (SELECT syllabus_id FROM syllabi)',
            'DELETE FROM subtopics WHERE topic_id NOT IN (SELECT topic_id FROM topics)',
            'DELETE FROM outcomes WHERE subtopic_id NOT IN (SELECT subtopic_id FROM subtopics)',
            'DELETE FROM lessons WHERE outcome_id NOT IN (SELECT outcome_id FROM outcomes)',
            'DELETE FROM lesson_phases WHERE lesson_id NOT IN (SELECT lesson_id FROM lessons)',
            'DELETE FROM lesson_texts WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases) OR text_id NOT IN (SELECT text_id FROM texts)',
            'DELETE FROM lesson_files WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases) OR media_id NOT IN (SELECT media_id FROM media)',
            'DELETE FROM texts WHERE text_id NOT IN (SELECT text_id FROM lesson_texts)',
            'DELETE FROM media WHERE media_id NOT IN (SELECT media_id FROM lesson_files)',
            'DELETE FROM lesson_assessments WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases) OR assessment_id NOT IN (SELECT assessment_id FROM assessments)',
            'DELETE FROM assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM lesson_assessments)',
            'DELETE FROM questions WHERE assessment_id NOT IN (SELECT assessment_id FROM assessments)',
            'DELETE FROM assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM questions)',
            'DELETE FROM lesson_assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM assessments)',
        ]);
    }



    /** Normalises the next questions after $after. Returns the last id, or null when done. */
    private function normalizeQuestions(PDO $db, int $after): ?int
    {
        $select = $db->prepare('SELECT question_id, question_type, options, correct_answer, words, answers FROM questions WHERE question_id > ? ORDER BY question_id LIMIT 200');
        $select->execute([$after]);
        $rows = $select->fetchAll(PDO::FETCH_ASSOC);
        $update = $db->prepare('UPDATE questions SET question_type=?, options=?, correct_answer=?, words=?, answers=? WHERE question_id=?');
        $db->beginTransaction();
        foreach ($rows as $row) {
            $type = self::QUESTION_ALIASES[$row['question_type']] ?? $row['question_type'];
            $correct = $row['correct_answer'];
            if (in_array($type, ['checklist', 'fillintheblanksnew'], true) || ($type === 'shortanswer' && is_string($correct) && str_starts_with($correct, '['))) {
                $correct = $this->jsonList($correct);
            } elseif (is_string($correct) && str_starts_with($correct, '[')) {
                $decoded = json_decode($correct, true);
                if (is_array($decoded)) $correct = $decoded[0] ?? null;
            }
            if (is_string($correct)) $correct = $this->cleanHtml($correct);
            $update->execute([
                $type, $this->jsonList($row['options']), $correct,
                $this->jsonList($row['words']), $this->jsonList($row['answers']), $row['question_id'],
            ]);
        }
        $db->commit();

        return count($rows) === 200 ? (int) end($rows)['question_id'] : null;
    }

    private function jsonList(?string $value): ?string
    {
        if (!$value) return null;
        $decoded = json_decode($value, true);
        if (is_string($decoded)) $decoded = json_decode($decoded, true);
        if (!is_array($decoded)) return null;
        if (!array_is_list($decoded)) $decoded = array_values($decoded);
        array_walk_recursive($decoded, function (&$item) {
            if (is_string($item)) $item = $this->cleanHtml($item);
        });
        return json_encode(array_values(array_filter($decoded, fn ($item) => $item !== null && $item !== '')), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    }

    private function cleanHtml(?string $html): ?string
    {
        if (!$html || !str_contains($html, '<')) return $html;
        // Some answers were saved with their HTML escaped twice (src=\"x.png\").
        // Left alone, the quote ends up inside the image address.
        if (preg_match('~=\s*\\\\"~', $html)) {
            $html = str_replace(['\\"', '\\/'], ['"', '/'], $html);
        }
        $prior = libxml_use_internal_errors(true);
        $document = new DOMDocument('1.0', 'UTF-8');
        $document->loadHTML('<!doctype html><html><body><div id="offline-root">'.$html.'</div></body></html>', LIBXML_NONET | LIBXML_HTML_NODEFDTD);
        $root = (new \DOMXPath($document))->query('//*[@id="offline-root"]')->item(0);
        if (!$root) return $html;
        $remove = [];
        foreach ($root->getElementsByTagName('*') as $node) {
            if (in_array(strtolower($node->nodeName), ['script', 'style', 'meta', 'link', 'xml'], true)) $remove[] = $node;
        }
        foreach ($remove as $node) $node->parentNode?->removeChild($node);
        $allowed = ['src', 'href', 'width', 'alt', 'colspan', 'rowspan', 'style', 'type', 'start', 'span'];
        foreach (iterator_to_array($root->getElementsByTagName('*')) as $node) {
            if (!$node instanceof DOMElement) continue;
            foreach (iterator_to_array($node->attributes) as $attribute) {
                if (!in_array($attribute->name, $allowed, true)) $node->removeAttribute($attribute->name);
            }
            $src = $node->getAttribute('src');
            // Cut off anything a broken quote let into the address: x.png%22%20alt=...
            $clean = preg_replace('~(?:\\\\|%5C)*(?:"|%22|&quot;).*$~is', '', $src);
            if ($clean !== $src) {
                $src = $clean;
                $node->setAttribute('src', $src);
            }
            if ($src && preg_match('~storage/((?:uploads|mediafiles)/[^?]+)~i', $src, $match)) {
                $node->setAttribute('src', 'https://elearningzambia.com/storage/'.$match[1]);
                if (strtolower($node->tagName) === 'iframe') {
                    $video = $document->createElement('video');
                    foreach (iterator_to_array($node->attributes) as $attribute) $video->setAttribute($attribute->name, $attribute->value);
                    while ($node->firstChild) $video->appendChild($node->firstChild);
                    $node->parentNode?->replaceChild($video, $node);
                }
            }
            if ($node->hasAttribute('style')) {
                $keep = ['color','background','background-color','font-size','font-weight','font-style','text-align','text-decoration','vertical-align','list-style-type','margin-left','border','border-top','border-right','border-bottom','border-left','border-color'];
                $styles = [];
                foreach (explode(';', $node->getAttribute('style')) as $style) {
                    [$name, $value] = array_pad(explode(':', $style, 2), 2, '');
                    $name = strtolower(trim($name)); $value = trim($value);
                    if ($value && in_array($name, $keep, true)) $styles[] = $name.': '.str_ireplace('windowtext', 'black', $value);
                }
                if ($styles) $node->setAttribute('style', implode('; ', $styles)); else $node->removeAttribute('style');
            }
        }
        $output = '';
        foreach ($root->childNodes as $child) $output .= $document->saveHTML($child);
        libxml_clear_errors(); libxml_use_internal_errors($prior);
        return trim($output);
    }

    /**
     * Every picture, video and lab file the built database needs. Reading the
     * built database, not the live one, lists only published content.
     */
    private function collectFiles(string $directory): array
    {
        $db = $this->sqlite($directory);
        $missing = [];
        // Activity fields are paths on the uploads disk, often without an
        // uploads/ prefix. Preserve the authored chips as well as the background.
        foreach (['texts' => 'text_id', 'questions' => 'question_id'] as $table => $key) {
            $rows = $db->query("SELECT `$key`, main_image, images FROM `$table`")->fetchAll(PDO::FETCH_ASSOC);
            foreach ($rows as $row) {
                foreach (['main_image', 'images'] as $column) {
                    $raw = trim((string) ($row[$column] ?? ''));
                    if ($raw === '' || str_starts_with($raw, 'data:')) continue;
                    $decoded = json_decode($raw, true);
                    if (is_string($decoded)) $decoded = json_decode($decoded, true);
                    if ($column === 'images' && is_array($decoded)) {
                        $update = $db->prepare("UPDATE `$table` SET `$column` = ? WHERE `$key` = ?");
                        $update->execute([json_encode($this->activityPiecePaths($decoded), JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR), $row[$key]]);
                        continue;
                    }
                    $path = rawurldecode(parse_url($raw, PHP_URL_PATH) ?: $raw);
                    $path = preg_replace('~^/?storage/~', '', ltrim($path, '/'));
                    if (str_contains($path, '..') || str_contains($path, '\\')) {
                        throw new RuntimeException('Unsafe activity resource path.');
                    }
                    $candidates = str_starts_with($path, 'uploads/') || str_starts_with($path, 'mediafiles/')
                        ? [$path] : ['uploads/'.$path, $path];
                    $source = null;
                    foreach ($candidates as $relative) {
                        $source = $this->resolveMedia($relative);
                        if ($source) break;
                    }
                    if (!$source) {
                        $missing[$relative] = ['path' => $relative, 'reason' => 'source_missing'];
                        $update = $db->prepare("UPDATE `$table` SET `$column` = '' WHERE `$key` = ?");
                        $update->execute([$row[$key]]);
                        continue;
                    }
                    if ($column === 'images') {
                        $chips = json_decode(file_get_contents($source), true, 512, JSON_THROW_ON_ERROR);
                        if (is_string($chips)) $chips = json_decode($chips, true, 512, JSON_THROW_ON_ERROR);
                        if (!is_array($chips)) throw new RuntimeException('Invalid saved activity pieces: '.$raw);
                        $value = json_encode($this->activityPiecePaths($chips), JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR);
                    } else {
                        // Canonical storage URL maps to media/<relative> on desktop.
                        $relative = str_starts_with($relative, 'uploads/') || str_starts_with($relative, 'mediafiles/') ? $relative : 'uploads/'.$relative;
                        $value = 'https://elearningzambia.com/storage/'.$relative;
                    }
                    $update = $db->prepare("UPDATE `$table` SET `$column` = ? WHERE `$key` = ?");
                    $update->execute([$value, $row[$key]]);
                }
            }
        }
        $references = [];
        foreach (self::MEDIA_COLUMNS as $table => $columns) {
            $available = array_intersect($columns, array_column($db->query('PRAGMA table_info(`'.$table.'`)')->fetchAll(PDO::FETCH_ASSOC), 'name'));
            if (!$available) continue;
            $select = $db->query('SELECT '.implode(',', array_map(fn ($c) => "`$c`", $available)).' FROM `'.$table.'`');
            while ($row = $select->fetch(PDO::FETCH_NUM)) {
                foreach ($row as $value) {
                    // JSON fields escape their slashes.
                    $value = str_replace('\/', '/', html_entity_decode((string) $value));
                    if (preg_match_all('~(?:https?://[^/]+)?/storage/((?:uploads|mediafiles)/[^"\'\s<>?#\\\\]+)|\b((?:uploads|mediafiles)/[^"\'\s<>?#\\\\]+)~i', $value, $matches, PREG_SET_ORDER)) {
                        foreach ($matches as $match) $references[rawurldecode($match[1] ?: $match[2])] = true;
                    }
                }
            }
        }

        $files = [];
        foreach (array_keys($references) as $relative) {
            if (str_contains($relative, '..') || str_contains($relative, '\\')) continue;
            $source = $this->resolveMedia($relative);
            if (!$source) {
                $missing[$relative] = ['path' => $relative, 'reason' => 'source_missing'];
                continue;
            }
            $files[] = ['path' => 'media/'.$relative, 'source' => $source];
        }

        if ($missing) {
            $this->sanitizeMissingMedia($db, array_keys($missing));
        }
        $this->omittedFiles = array_values($missing);

        array_push($files, ...$this->labFiles($directory));
        usort($files, fn ($a, $b) => strcmp($a['path'], $b['path']));

        return $files;
    }

    /** Hosts the labs call that are tracking or need the internet, and are left alone. */
    private const LAB_SKIP_HOSTS = [
        'googletagmanager.com', 'google-analytics.com', 'cloudflareinsights.com',
        'physics.bu.edu', 'creativecommons.org', 'purl.org', 'phet.colorado.edu',
        'golabz.eu', 'github.com',
    ];

    /**
     * The virtual labs, as the offline app expects them under labs/: every
     * file of the website's lab folder, the library copies under
     * labs/vendor/, and labs/labs.json listing the labs. Lab pages that load
     * libraries from the internet are rewritten to load the copies instead.
     */
    private function labFiles(string $directory): array
    {
        $settings = $this->labSettings();
        $source = $settings['source'];
        $vendor = $settings['vendor'];
        if (!is_dir($source)) return [];
        $generated = $directory.'/.generated/labs';

        $files = [];
        foreach ($this->filesUnder($source) as $relative => $path) {
            if (preg_match('/\.(x?html?)$/i', $relative)) {
                $html = (string) file_get_contents($path);
                $local = $this->localiseLab($html, $relative, $vendor);
                if ($local !== $html) {
                    $path = $generated.'/'.$relative;
                    if (!is_dir(dirname($path))) mkdir(dirname($path), 0775, true);
                    file_put_contents($path, $local);
                }
            }
            $files[] = ['path' => 'labs/'.$relative, 'source' => $path];
        }
        foreach ($this->filesUnder($vendor) as $relative => $path) {
            $files[] = ['path' => 'labs/vendor/'.$relative, 'source' => $path];
        }

        $names = $settings['subject_names'];
        $list = [];
        foreach ($settings['labs'] as $subject => $labs) {
            foreach ($labs as $id => $lab) {
                if (!is_file($source.'/'.$lab['htmlFile'])) continue;
                $list[] = [
                    'id' => $id,
                    'subject' => $names[$subject] ?? ucfirst($subject),
                    'title' => $lab['title'],
                    'description' => $lab['description'],
                    'file' => $lab['htmlFile'],
                ];
            }
        }
        if (!$list) return [];
        if (!is_dir($generated)) mkdir($generated, 0775, true);
        file_put_contents($generated.'/labs.json', json_encode($list, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_PRETTY_PRINT | JSON_THROW_ON_ERROR));
        $files[] = ['path' => 'labs/labs.json', 'source' => $generated.'/labs.json'];

        return $files;
    }

    /** Points a lab page's internet libraries at the copies in labs/vendor/. */
    private function localiseLab(string $html, string $relative, string $vendor): string
    {
        preg_match_all('~<(?:script|link)\b[^>]*?\b(?:src|href)\s*=\s*["\']((?:https?:)?//[^"\']+)["\']~i', $html, $matches);
        $depth = substr_count($relative, '/');
        foreach (array_unique($matches[1]) as $url) {
            $full = str_starts_with($url, '//') ? 'https:'.$url : $url;
            $parts = parse_url($full);
            $host = $parts['host'] ?? '';
            foreach (self::LAB_SKIP_HOSTS as $skip) {
                if (str_ends_with($host, $skip)) continue 2;
            }
            // Same layout as tool/build_labs.py: vendor/<host>/<path>.
            $path = trim($parts['path'] ?? '', '/') ?: 'index';
            if (pathinfo($path, PATHINFO_EXTENSION) === '') $path .= '/index.js';
            if (!is_file($vendor.'/'.$host.'/'.$path)) continue; // no copy: leave it online
            $local = str_repeat('../', $depth).'vendor/'.$host.'/'.$path;
            $html = str_replace(['"'.$url.'"', "'".$url."'"], ['"'.$local.'"', "'".$local."'"], $html);
        }

        return $html;
    }

    /** Files under $root, keyed by path relative to it, in a stable order. */
    private function filesUnder(string $root): array
    {
        if ($root === '' || !is_dir($root)) return [];
        $files = [];
        $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($root, \FilesystemIterator::SKIP_DOTS));
        foreach ($iterator as $file) {
            if (!$file->isFile() || $file->getFilename() === '.DS_Store') continue;
            $relative = str_replace(DIRECTORY_SEPARATOR, '/', substr($file->getPathname(), strlen($root) + 1));
            if (str_contains($relative, '..') || str_contains($relative, '\\')) continue;
            $files[$relative] = $file->getPathname();
        }
        ksort($files);

        return $files;
    }

    /** Remove references to unavailable files while preserving surrounding lesson content. */
    private function sanitizeMissingMedia(PDO $db, array $missing): void
    {
        $missing = array_fill_keys(array_map(fn ($path) => strtolower(ltrim(str_replace('\\', '/', $path), '/')), $missing), true);
        foreach (self::MEDIA_COLUMNS as $table => $columns) {
            $key = self::KEYS[$table] ?? null;
            if (!$key) continue;
            $available = array_intersect($columns, array_column($db->query('PRAGMA table_info(`'.$table.'`)')->fetchAll(PDO::FETCH_ASSOC), 'name'));
            foreach ($available as $column) {
                $select = $db->query("SELECT `$key`, `$column` FROM `$table` WHERE `$column` IS NOT NULL AND `$column` <> ''");
                $update = $db->prepare("UPDATE `$table` SET `$column` = ? WHERE `$key` = ?");
                while ([$id, $value] = $select->fetch(PDO::FETCH_NUM)) {
                    $clean = $this->removeMissingMediaReferences((string) $value, $missing);
                    if ($clean !== (string) $value) $update->execute([$clean, $id]);
                }
            }
        }
    }

    private function removeMissingMediaReferences(string $value, array $missing): string
    {
        $decoded = json_decode($value, true);
        if (json_last_error() === JSON_ERROR_NONE && is_array($decoded)) {
            $clean = $this->cleanMissingMediaJson($decoded, $missing);
            return json_encode($clean, JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_INVALID_UTF8_SUBSTITUTE);
        }

        if (str_contains($value, '<') && class_exists(DOMDocument::class)) {
            $prior = libxml_use_internal_errors(true);
            $document = new DOMDocument('1.0', 'UTF-8');
            $document->loadHTML('<?xml encoding="utf-8" ?><div>'.$value.'</div>', LIBXML_HTML_NOIMPLIED | LIBXML_HTML_NODEFDTD);
            $xpath = new \DOMXPath($document);
            foreach ($xpath->query('//*[@src or @poster or @href]') ?: [] as $node) {
                foreach (['src', 'poster', 'href'] as $attribute) {
                    if (!$node->hasAttribute($attribute) || !$this->isMissingMediaReference($node->getAttribute($attribute), $missing)) continue;
                    if (in_array(strtolower($node->nodeName), ['img', 'video', 'audio', 'source', 'iframe'], true)) {
                        $node->parentNode?->removeChild($node);
                    } else {
                        $node->removeAttribute($attribute);
                    }
                    break;
                }
            }
            $output = '';
            $root = $document->getElementsByTagName('div')->item(0);
            if ($root) foreach ($root->childNodes as $child) $output .= $document->saveHTML($child);
            libxml_clear_errors();
            libxml_use_internal_errors($prior);
            return trim($output);
        }

        if ($this->isMissingMediaReference($value, $missing)) return '';
        return preg_replace_callback(
            '~(?:https?://[^/\s"\'<>]+)?/storage/((?:uploads|mediafiles)/[^"\'\s<>?#\\\\]+)|\b((?:uploads|mediafiles)/[^"\'\s<>?#\\\\]+)~i',
            function (array $match) use ($missing): string {
                $reference = rawurldecode($match[1] ?: $match[2]);
                return isset($missing[strtolower(ltrim($reference, '/'))]) ? '' : $match[0];
            },
            $value
        ) ?? $value;
    }

    private function cleanMissingMediaJson(mixed $value, array $missing): mixed
    {
        if (is_string($value)) return $this->removeMissingMediaReferences($value, $missing);
        if (!is_array($value)) return $value;
        foreach ($value as $key => $item) $value[$key] = $this->cleanMissingMediaJson($item, $missing);
        return $value;
    }

    private function isMissingMediaReference(string $value, array $missing): bool
    {
        $value = html_entity_decode(str_replace('\\/', '/', trim($value)), ENT_QUOTES | ENT_HTML5);
        if ($value === '') return false;
        $path = rawurldecode(parse_url($value, PHP_URL_PATH) ?: $value);
        if (preg_match('~(?:^|/)storage/((?:uploads|mediafiles)/.+)$~i', $path, $match)) $path = $match[1];
        $path = strtolower(ltrim($path, '/'));
        return isset($missing[$path]);
    }

    /** Saved pieces may contain image filenames instead of embedded base64. */
    private function activityPiecePaths(array $pieces): array
    {
        foreach ($pieces as $key => $piece) {
            if (!is_string($piece) || str_starts_with($piece, 'data:')) continue;
            $path = rawurldecode(parse_url($piece, PHP_URL_PATH) ?: $piece);
            if (!preg_match('~\.(png|jpe?g|gif|webp|svg)$~i', $path)) continue;
            $path = preg_replace('~^/?storage/~', '', ltrim($path, '/'));
            if (str_contains($path, '..') || str_contains($path, '\\')) {
                throw new RuntimeException('Unsafe activity piece path.');
            }
            if (!str_starts_with($path, 'uploads/') && !str_starts_with($path, 'mediafiles/')) $path = 'uploads/'.$path;
            $pieces[$key] = 'https://elearningzambia.com/storage/'.$path;
        }
        return $pieces;
    }

    private function resolveMedia(string $relative): ?string
    {
        $candidates = str_starts_with($relative, 'uploads/')
            ? [public_path($relative), storage_path('app/public/'.$relative), public_path('storage/'.$relative)]
            : [storage_path('app/public/'.$relative), public_path($relative), public_path('storage/'.$relative)];
        if (str_starts_with($relative, 'uploads/')) $candidates[] = storage_path('app/public/'.substr($relative, 8));
        $roots = [realpath(storage_path('app/public')), realpath(public_path())];
        foreach ($candidates as $candidate) {
            $real = realpath($candidate);
            if (!$real || !is_file($real)) continue;
            foreach ($roots as $root) {
                if ($root && str_starts_with($real, $root.DIRECTORY_SEPARATOR)) return $real;
            }
        }

        // Legacy rows sometimes say mediafiles/<hash> although the image was
        // saved to the uploads disk (or vice versa). Recover only an unambiguous
        // same-name file from known public media roots.
        $name = basename($relative);
        if ($name === '') return null;
        if ($this->mediaBasenameIndex === null) {
            $index = [];
            $mediaDirs = [
                storage_path('app/public/uploads'), storage_path('app/public/mediafiles'),
                public_path('uploads'), public_path('mediafiles'),
            ];
            $visited = [];
            foreach ($mediaDirs as $mediaDir) {
                $realDir = realpath($mediaDir);
                if (!$realDir || isset($visited[$realDir])) continue;
                $visited[$realDir] = true;
                $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($realDir, \FilesystemIterator::SKIP_DOTS));
                foreach ($iterator as $item) {
                    if (!$item->isFile()) continue;
                    $realFile = $item->getRealPath();
                    if ($realFile) $index[$item->getFilename()][] = $realFile;
                }
            }
            $this->mediaBasenameIndex = $index;
        }
        $matches = array_values(array_unique($this->mediaBasenameIndex[$name] ?? []));
        if (count($matches) === 1) return $matches[0];
        if (count($matches) > 1) {
            $hashes = array_unique(array_map('hash_file', array_fill(0, count($matches), 'sha256'), $matches));
            if (count($hashes) === 1) return $matches[0];
        }
        return null;
    }

    private function removeTree(string $path): void
    {
        if (!is_dir($path)) return;
        $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($path, \FilesystemIterator::SKIP_DOTS), \RecursiveIteratorIterator::CHILD_FIRST);
        foreach ($iterator as $item) $item->isDir() ? rmdir($item->getPathname()) : unlink($item->getPathname());
        rmdir($path);
    }

    private function pruneOldBundles(string $current): void
    {
        $directories = glob($this->root.'/[a-f0-9]*', GLOB_ONLYDIR) ?: [];
        $directories = array_values(array_filter($directories, fn ($path) => preg_match('/^[a-f0-9]{64}$/', basename($path))));
        usort($directories, fn ($a, $b) => filemtime($b) <=> filemtime($a));
        $keep = array_slice(array_values(array_unique(array_merge([$current], $directories))), 0, 3);
        foreach ($directories as $directory) if (!in_array($directory, $keep, true)) $this->removeTree($directory);
    }
}

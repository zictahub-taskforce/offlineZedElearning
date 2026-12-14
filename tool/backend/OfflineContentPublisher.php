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
        'multiple_choice' => 'multiplechoice', 'single' => 'multiplechoice',
        'true_false' => 'trueorfalse', 'short_answer' => 'shortanswer',
        'text' => 'shortanswer', 'multiple_select' => 'checklist',
        'fillintheblank' => 'fillintheblanksnew',
        'fill_in_the_blank' => 'fillintheblanksnew',
        'fill_in_blanks_new' => 'fillintheblanksnew',
    ];

    private string $root;
    private array $fileHashCache = [];

    public function __construct()
    {
        $this->root = storage_path('app/private/offline-content');
    }

    /** Return the directory containing a current manifest and verified files. */
    public function currentDirectory(): string
    {
        if (!extension_loaded('pdo_sqlite')) {
            throw new RuntimeException('The server needs PHP pdo_sqlite to publish offline lessons.');
        }

        if (!is_dir($this->root) && !mkdir($this->root, 0775, true) && !is_dir($this->root)) {
            throw new RuntimeException('Could not create the private offline-content folder.');
        }
        $lock = fopen($this->root.'/.build.lock', 'c');
        if (!$lock || !flock($lock, LOCK_EX)) {
            throw new RuntimeException('Could not lock the offline-content publisher.');
        }

        try {
            $version = $this->fingerprint();
            $directory = $this->root.'/'.$version;
            if (is_file($directory.'/manifest.json')) {
                return $directory;
            }

            $temporary = $this->root.'/.building-'.bin2hex(random_bytes(8));
            mkdir($temporary, 0775, true);
            try {
                $this->buildDatabase($temporary.'/content.db');
                $files = $this->collectFiles($temporary);
                $manifest = [
                    'format_version' => 1,
                    'version' => $version,
                    'database' => [
                        'path' => 'files/'.$version.'/content.db',
                        'size' => filesize($temporary.'/content.db'),
                        'sha256' => hash_file('sha256', $temporary.'/content.db'),
                    ],
                    'files' => array_map(fn ($file) => [
                        ...$file,
                        'url' => 'files/'.$version.'/'.$file['path'],
                    ], $files),
                ];
                file_put_contents($temporary.'/files.json', json_encode(
                    $this->fileMap,
                    JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR
                ));
                file_put_contents($temporary.'/manifest.json', json_encode(
                    $manifest,
                    JSON_UNESCAPED_SLASHES | JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR
                ));

                // If content changed while the snapshot was being made, never publish
                // a version label that describes a different database state.
                if ($version !== $this->fingerprint()) {
                    throw new RuntimeException('Content changed during export. Please retry.');
                }
                if (!rename($temporary, $directory)) {
                    throw new RuntimeException('Could not publish the offline content snapshot.');
                }
                file_put_contents($this->root.'/file-hashes.json', json_encode(
                    $this->fileHashCache,
                    JSON_UNESCAPED_SLASHES | JSON_THROW_ON_ERROR
                ));
                $this->pruneOldBundles($directory);
                return $directory;
            } catch (\Throwable $error) {
                $this->removeTree($temporary);
                throw $error;
            }
        } finally {
            flock($lock, LOCK_UN);
            fclose($lock);
        }
    }

    /** Route keys map only to files referenced by the exported content. */
    public function resolveFile(string $directory, string $routePath): ?string
    {
        if ($routePath === 'content.db') {
            return is_file($directory.'/content.db') ? $directory.'/content.db' : null;
        }
        if (str_contains($routePath, '\\') || str_contains($routePath, '..')) {
            return null;
        }
        $mapPath = $directory.'/files.json';
        if (!is_file($mapPath)) return null;
        $map = json_decode(file_get_contents($mapPath), true);
        $file = is_array($map) ? ($map[$routePath] ?? null) : null;
        return is_string($file) && is_file($file) ? $file : null;
    }

    public function directoryForVersion(string $version): ?string
    {
        if (!preg_match('/^[a-f0-9]{64}$/', $version)) return null;
        $directory = $this->root.'/'.$version;
        return is_file($directory.'/manifest.json') ? $directory : null;
    }

    private array $fileMap = [];

    private function fingerprint(): string
    {
        $state = [];
        foreach (self::TABLES as $table) {
            $state[$table] = DB::table($table)
                ->selectRaw('COUNT(*) AS row_count, MAX(updated_at) AS newest')
                ->first();
        }
        $labsRoot = public_path('offline-content/labs');
        if (is_dir($labsRoot)) {
            $labFiles = [];
            $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($labsRoot, \FilesystemIterator::SKIP_DOTS));
            foreach ($iterator as $file) {
                if ($file->isFile()) $labFiles[substr($file->getPathname(), strlen($labsRoot) + 1)] = [$file->getSize(), $file->getMTime()];
            }
            ksort($labFiles);
            $state['labs'] = $labFiles;
        }
        return hash('sha256', json_encode($state, JSON_THROW_ON_ERROR));
    }

    private function buildDatabase(string $path): void
    {
        $schemaPath = database_path('offline_schema.sql');
        if (!is_file($schemaPath)) {
            throw new RuntimeException('The offline SQLite schema has not been installed.');
        }
        $sqlite = new PDO('sqlite:'.$path);
        $sqlite->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
        $sqlite->exec(file_get_contents($schemaPath));
        $sqlite->exec('PRAGMA journal_mode=DELETE');

        foreach (self::TABLES as $table) {
            $sqliteColumns = array_column($sqlite->query('PRAGMA table_info(`'.$table.'`)')->fetchAll(PDO::FETCH_ASSOC), 'name');
            $sourceColumns = Schema::getColumnListing($table);
            $columns = array_values(array_intersect($sqliteColumns, $sourceColumns));
            if (!$columns) continue;
            $quoted = implode(',', array_map(fn ($column) => '`'.$column.'`', $columns));
            $marks = implode(',', array_fill(0, count($columns), '?'));
            $insert = $sqlite->prepare("INSERT INTO `$table` ($quoted) VALUES ($marks)");
            $key = self::KEYS[$table];
            $query = DB::table($table);
            if (in_array('deleted_at', $sourceColumns, true)) $query->whereNull('deleted_at');
            if ($table === 'lessons') $query->where('status', 3);
            $query->select($columns)->chunkById(500, function ($rows) use ($table, $columns, $insert, $sqlite) {
                $sqlite->beginTransaction();
                foreach ($rows as $row) {
                    $values = [];
                    foreach ($columns as $column) {
                        $value = $row->$column;
                        if ($column === 'user_id' && in_array($table, ['lessons', 'texts', 'media', 'assessments'], true)) {
                            $value = 0;
                        }
                        $values[] = $value;
                    }
                    $insert->execute($values);
                }
                $sqlite->commit();
            }, $key);
        }

        foreach ($this->pruneQueries() as $query) $sqlite->exec($query);
        $sqlite->exec("UPDATE media SET media_url = 'mediafiles/' || media_url WHERE media_url <> '' AND instr(media_url, '/') = 0");
        $sqlite->exec("UPDATE media SET media_url_480p = 'mediafiles/' || media_url_480p WHERE media_url_480p <> '' AND instr(media_url_480p, '/') = 0");
        $sqlite->exec("UPDATE media SET media_url = media_url_480p WHERE media_type LIKE 'video/%' AND media_url_480p <> ''");

        $this->cleanHtmlColumns($sqlite);
        $this->normalizeQuestions($sqlite);
        foreach (['users', 'answers', 'lesson_progress'] as $privateTable) {
            if ((int)$sqlite->query("SELECT COUNT(*) FROM `$privateTable`")->fetchColumn() !== 0) {
                throw new RuntimeException('Private learner records appeared in the offline database.');
            }
        }
        $sqlite->exec('PRAGMA optimize');
        $sqlite->exec('VACUUM');
        $sqlite = null;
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
            "DELETE FROM questions WHERE question_type IN ('draganddrop', 'drag_and_drop', 'dragdrop')",
            'DELETE FROM assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM questions)',
            'DELETE FROM lesson_assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM assessments)',
        ]);
    }

    private function cleanHtmlColumns(PDO $db): void
    {
        foreach ([
            ['texts', 'text_id', 'text_content'], ['media', 'media_id', 'media_description'],
            ['lesson_phases', 'lesson_phase_id', 'tip'], ['questions', 'question_id', 'question_text'],
        ] as [$table, $key, $column]) {
            $select = $db->query("SELECT `$key`, `$column` FROM `$table` WHERE `$column` LIKE '%<%'");
            $update = $db->prepare("UPDATE `$table` SET `$column` = ? WHERE `$key` = ?");
            while ($row = $select->fetch(PDO::FETCH_NUM)) $update->execute([$this->cleanHtml($row[1]), $row[0]]);
        }
    }

    private function normalizeQuestions(PDO $db): void
    {
        $rows = $db->query('SELECT question_id, question_type, options, correct_answer, words, answers FROM questions')->fetchAll(PDO::FETCH_ASSOC);
        $update = $db->prepare('UPDATE questions SET question_type=?, options=?, correct_answer=?, words=?, answers=? WHERE question_id=?');
        foreach ($rows as $row) {
            $type = self::QUESTION_ALIASES[$row['question_type']] ?? $row['question_type'];
            $correct = $row['correct_answer'];
            if (in_array($type, ['checklist', 'fillintheblanksnew'], true)) {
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

    private function collectFiles(string $directory): array
    {
        $this->fileMap = [];
        $cachePath = $this->root.'/file-hashes.json';
        $cache = is_file($cachePath) ? json_decode(file_get_contents($cachePath), true) : [];
        $this->fileHashCache = is_array($cache) ? $cache : [];
        $references = [];
        foreach ([
            'media' => ['media_url', 'media_url_480p', 'media_description'],
            'texts' => ['text_content', 'images', 'main_image', 'selections', 'practical_activity_tip'],
            'questions' => ['question_text', 'options', 'correct_answer', 'words', 'answers', 'images', 'main_image'],
        ] as $table => $columns) {
            $available = array_intersect($columns, Schema::getColumnListing($table));
            if (!$available) continue;
            $query = DB::table($table)->select($available);
            if (in_array('deleted_at', Schema::getColumnListing($table), true)) $query->whereNull('deleted_at');
            foreach ($query->cursor() as $row) {
                foreach ($available as $column) {
                    $value = (string)($row->$column ?? '');
                    if (preg_match_all('~(?:https?://[^/]+)?/storage/((?:uploads|mediafiles)/[^"\'\s<>?#]+)|\b((?:uploads|mediafiles)/[^"\'\s<>?#]+)~i', html_entity_decode($value), $matches, PREG_SET_ORDER)) {
                        foreach ($matches as $match) $references[] = rawurldecode($match[1] ?: $match[2]);
                    }
                }
            }
        }
        $files = [];
        foreach (array_unique($references) as $relative) {
            if (str_contains($relative, '..') || str_contains($relative, '\\')) continue;
            $source = $this->resolveMedia($relative);
            if (!$source) continue;
            $path = 'media/'.$relative;
            $metadata = ['size' => filesize($source), 'mtime' => filemtime($source)];
            $cacheKey = realpath($source);
            $cached = $this->fileHashCache[$cacheKey] ?? null;
            $hash = is_array($cached) && $cached['size'] === $metadata['size'] && $cached['mtime'] === $metadata['mtime']
                ? $cached['sha256']
                : hash_file('sha256', $source);
            $this->fileHashCache[$cacheKey] = $metadata + ['sha256' => $hash];
            $files[] = [
                'path' => $path,
                'size' => filesize($source),
                'sha256' => $hash,
            ];
            $this->fileMap[$path] = $source;
        }

        // A separately built labs bundle can be deployed here. It is optional
        // until the web release includes the offline lab assets.
        $labsRoot = public_path('offline-content/labs');
        if (is_dir($labsRoot)) {
            $iterator = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($labsRoot, \FilesystemIterator::SKIP_DOTS));
            foreach ($iterator as $file) {
                if (!$file->isFile()) continue;
                $relative = str_replace(DIRECTORY_SEPARATOR, '/', substr($file->getPathname(), strlen($labsRoot) + 1));
                $path = 'labs/'.$relative;
                $metadata = ['size' => $file->getSize(), 'mtime' => $file->getMTime()];
                $cacheKey = realpath($file->getPathname());
                $cached = $this->fileHashCache[$cacheKey] ?? null;
                $hash = is_array($cached) && $cached['size'] === $metadata['size'] && $cached['mtime'] === $metadata['mtime']
                    ? $cached['sha256']
                    : hash_file('sha256', $file->getPathname());
                $this->fileHashCache[$cacheKey] = $metadata + ['sha256' => $hash];
                $files[] = ['path' => $path, 'size' => $file->getSize(), 'sha256' => $hash];
                $this->fileMap[$path] = $file->getPathname();
            }
        }
        usort($files, fn ($a, $b) => strcmp($a['path'], $b['path']));
        return $files;
    }

    private function resolveMedia(string $relative): ?string
    {
        $candidates = [storage_path('app/public/'.$relative), public_path($relative), public_path('storage/'.$relative)];
        $roots = [realpath(storage_path('app/public')), realpath(public_path())];
        foreach ($candidates as $candidate) {
            $real = realpath($candidate);
            if (!$real || !is_file($real)) continue;
            foreach ($roots as $root) {
                if ($root && str_starts_with($real, $root.DIRECTORY_SEPARATOR)) return $real;
            }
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

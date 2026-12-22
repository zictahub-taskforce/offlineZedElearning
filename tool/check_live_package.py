"""Checks the website's published offline package: is every file the lessons need in it?

    python tool/check_live_package.py                       # https://elearningzambia.com
    python tool/check_live_package.py https://staging.example.org

Downloads the manifest and the compressed database (about 13 MB, content only,
no learner data), verifies their fingerprints, then lists any picture, video or
activity file the database refers to that the package doesn't contain. Nothing
is written outside a temporary folder. Exits with 1 if something is missing.
"""
import gzip
import hashlib
import json
import re
import sqlite3
import sys
import tempfile
import urllib.request
from pathlib import Path

REFERENCE = re.compile(
    r'(?:https?://(?:www\.)?elearningzambia\.com)?/storage/((?:uploads|mediafiles|practicalactivities)/[^"\'\s<>?#\\]+)'
    # A bare path, not part of a link to another website.
    r'|(?<![/\w.:-])((?:uploads|mediafiles|practicalactivities)/[^"\'\s<>?#\\]+)', re.I)
COLUMNS = {
    'media': ['media_url', 'media_description'],
    'lesson_phases': ['tip'],
    'texts': ['text_content', 'images', 'main_image', 'selections', 'practical_activity_tip'],
    'questions': ['question_text', 'options', 'correct_answer', 'words', 'answers', 'images', 'main_image'],
}


def fetch(url):
    request = urllib.request.Request(url, headers={'User-Agent': 'zed-offline-check'})
    with urllib.request.urlopen(request, timeout=120) as r:
        return r.read()


def main():
    site = (sys.argv[1] if len(sys.argv) > 1 else 'https://elearningzambia.com').rstrip('/')
    api = site + '/api/offline/v1/'
    manifest = json.loads(fetch(api + 'manifest.json'))
    files = {f['path'] for f in manifest['files']}
    print(f"version {manifest['version'][:12]}  files {len(files)}  "
          f"media {sum(f['size'] for f in manifest['files']) / 1e9:.1f} GB")

    gz_entry = manifest.get('database_gzip')
    entry = manifest['database']
    if gz_entry:
        data = fetch(api + gz_entry['path'])
        assert hashlib.sha256(data).hexdigest() == gz_entry['sha256'], 'compressed database fingerprint'
        data = gzip.decompress(data)
    else:
        data = fetch(api + entry['path'])
    assert hashlib.sha256(data).hexdigest() == entry['sha256'], 'database fingerprint'
    print('database verified', f"{len(data) / 1e6:.0f} MB")

    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / 'content.db'
        path.write_bytes(data)
        db = sqlite3.connect(path)
        missing = {}
        for table, wanted in COLUMNS.items():
            info = db.execute(f'pragma table_info({table})').fetchall()
            present = {c[1] for c in info}
            key = info[0][1]
            for column in [c for c in wanted if c in present]:
                for row_id, value in db.execute(f'select {key}, {column} from {table} where {column} <> ""'):
                    value = str(value).replace('\\/', '/')
                    for a, b in REFERENCE.findall(value):
                        relative = urllib.request.unquote(a or b)
                        # Activity files without a folder are saved under uploads/.
                        candidates = {'media/' + relative, 'media/uploads/' + relative}
                        if not candidates & files:
                            missing.setdefault(f'{table}.{column}', []).append((row_id, relative))
        questions = db.execute('select count(*) from questions').fetchone()[0]
        lessons = db.execute('select count(*) from lessons').fetchone()[0]
        db.close()

    labs = 'labs/labs.json' in files
    omitted = manifest.get('omitted_files', [])
    print(f'lessons {lessons}  questions {questions}  labs {"yes" if labs else "NO"}  '
          f'omitted on the server {len(omitted)}')
    for where, items in sorted(missing.items()):
        print(f'  missing from package, {where}: {len(items)}  e.g. {items[0]}')
    if omitted:
        print('  files the server could not find (re-upload these):')
        for item in omitted[:20]:
            print('   ', item.get('path'))
    ok = labs and not missing
    print('OK' if ok else 'PROBLEMS FOUND')
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()

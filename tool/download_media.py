"""Download the media used by the offline database so the app works without internet.

    python tool/download_media.py              # images
    python tool/download_media.py --videos     # images and videos (several GB)

Files go to offline_media/ (gitignored). The Windows build copies that folder
next to the .exe. Run tool/build_offline_db.py first; re-running this only
fetches what is missing.
"""
import argparse
import json
import re
import sqlite3
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

from build_offline_db import OUT, ROOT
from clean_html import MEDIA_BASE_URL

DEST = ROOT / "offline_media"
WORKERS = 4  # production is on shared hosting; be gentle


def media_paths(db, videos):
    kinds = "media_type LIKE 'image/%'" + (" OR media_type LIKE 'video/%'" if videos else "")
    paths = {p for (p,) in db.execute(f"SELECT media_url FROM media WHERE media_url <> '' AND ({kinds})")}
    embedded = re.compile(re.escape(MEDIA_BASE_URL) + r"""([^"'\\\\]+)""")
    for table, col in (("texts", "text_content"), ("media", "media_description"), ("lesson_phases", "tip"),
                       ("texts", "practical_activity_tip"), ("assessments", "assessment_description"),
                       ("questions", "question_text"), ("questions", "options"), ("questions", "correct_answer"),
                       ("questions", "hint"), ("questions", "words"), ("questions", "answers")):
        for (html,) in db.execute(f"SELECT {col} FROM {table} WHERE {col} IS NOT NULL"):
            value = str(html).replace('\\/', '/')
            paths.update(urllib.parse.unquote(p) for p in re.findall(r'''\b((?:uploads|mediafiles)/[^"'\s<>?#\\]+)''', value))
    # Practical activities and drag-and-drop questions keep a separate main
    # image path rather than referencing it from HTML or the media table.
    for table, field in ((t, c) for t in ("texts", "questions") for c in ("main_image", "images")):
        for (raw,) in db.execute(f"SELECT {field} FROM {table} WHERE COALESCE({field}, '') <> ''"):
            value = str(raw).strip()
            if value.startswith(('data:', '[', '{', '"')):
                continue  # Embedded image data travels inside the SQLite snapshot.
            if value.startswith(MEDIA_BASE_URL):
                value = value[len(MEDIA_BASE_URL):]
            elif value.startswith("/storage/"):
                value = value[len("/storage/"):]
            elif value.startswith("https://") or value.startswith("http://"):
                parsed = urllib.parse.urlparse(value)
                value = urllib.parse.unquote(parsed.path.removeprefix("/storage/"))
            else:
                value = value.lstrip("/")
            if not value.startswith(('uploads/', 'mediafiles/')):
                value = 'uploads/' + value
            if value and ".." not in value.split("/"):
                paths.add(urllib.parse.unquote(value))
    if not videos:  # some authors embed videos directly in the lesson text
        paths = {p for p in paths if not p.lower().endswith((".mp4", ".webm", ".mov", ".mpeg", ".ogg"))}
    return sorted(p for p in paths if ".." not in p)


def fetch(path):
    target = DEST / path
    if target.exists():
        return 0, None
    try:
        urls = [MEDIA_BASE_URL + urllib.parse.quote(path)]
        if path.startswith('uploads/'):
            urls.insert(0, MEDIA_BASE_URL.removesuffix('storage/') + urllib.parse.quote(path))
            urls.append(MEDIA_BASE_URL + urllib.parse.quote(path.removeprefix('uploads/')))
        for index, url in enumerate(urls):
            try:
                request = urllib.request.Request(url, headers={"User-Agent": "zed-offline-builder", "Cache-Control": "no-transform", "Accept-Encoding": "identity"})
                response = urllib.request.urlopen(request, timeout=60)
                break
            except urllib.error.HTTPError as error:
                if error.code != 404 or index == len(urls) - 1:
                    raise
        with response as r:
            if r.headers.get_content_maintype() not in ("image", "video") and not path.endswith('.txt'):
                return 0, f"{path}: unexpected {r.headers.get_content_type()}"
            data = r.read()
            if path.endswith('.txt'):
                chips = json.loads(data)
                if isinstance(chips, str): chips = json.loads(chips)
                if not isinstance(chips, list): raise ValueError('Invalid activity image pieces')
    except (urllib.error.URLError, OSError, ValueError) as e:
        return 0, f"{path}: {e}"
    target.parent.mkdir(parents=True, exist_ok=True)
    part = target.with_name(target.name + ".part")
    part.write_bytes(data)
    part.replace(target)
    return len(data), None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--videos", action="store_true")
    args = ap.parse_args()
    db = sqlite3.connect(OUT)
    paths = media_paths(db, args.videos)
    db.close()  # so the database can be rebuilt while this runs
    print(f"{len(paths)} files referenced")
    total, failed = 0, []
    with ThreadPoolExecutor(WORKERS) as pool:
        for i, (size, error) in enumerate(pool.map(fetch, paths), 1):
            total += size
            if error:
                failed.append(error)
            if i % 250 == 0:
                print(f"{i}/{len(paths)}  {total / 1e6:.0f} MB", flush=True)
    print(f"done: {total / 1e6:.0f} MB downloaded, {len(failed)} failed")
    for f in failed:
        print("  " + f)
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()

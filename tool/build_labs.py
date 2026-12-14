"""Copy the web platform's virtual labs and make them work without internet.

    python tool/build_labs.py path/to/elearning-v2-front-end

The lab list comes from $labMappings in the web platform's routes/web.php, so
the app offers the same labs as the website. The lab files are copied from
public/public_html. Libraries the labs load from the internet (jQuery,
Bootstrap, Chart.js, three.js and so on) are downloaded once into vendor/ and
the labs are pointed at those copies.

Output goes to offline_labs/ (gitignored); the Windows build ships it as labs/.
"""
import argparse
import json
import os
import re
import shutil
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "offline_labs"

# Tracking and counters: harmless when they fail offline, and not wanted anyway.
SKIP_HOSTS = ("googletagmanager.com", "google-analytics.com", "cloudflareinsights.com",
              "physics.bu.edu", "creativecommons.org", "purl.org", "phet.colorado.edu",
              # Only used when a lab is embedded in another site.
              "golabz.eu",
              # A web page about the file, not the file; it never worked.
              "github.com")

# Original hosts that no longer answer, and a mirror of the same file.
MIRRORS = {
    "https://jsxgraph.uni-bayreuth.de/distrib/jsxgraphcore.js":
        "https://cdn.jsdelivr.net/npm/jsxgraph/distrib/jsxgraphcore.js",
}

SUBJECT_NAMES = {"physics": "Physics", "chemistry": "Chemistry", "biology": "Biology", "math": "Mathematics"}

# <script src="https://...">, <link href="https://..."> and protocol-relative "//..." forms.
LIBRARY = re.compile(r"""<(?:script|link)\b[^>]*?\b(?:src|href)\s*=\s*["']((?:https?:)?//[^"']+)["']""", re.I)
CSS_URL = re.compile(r"""url\(\s*["']?(?!data:|https?:|//|#)([^"')?#]+)[^"')]*["']?\s*\)""")


def read_labs(web):
    """The labs the website lists, from $labMappings in routes/web.php."""
    php = (web / "routes" / "web.php").read_text(encoding="utf8")
    block = php[php.index("$labMappings = ["):]
    block = block[:block.index("];") + 2]
    labs = []
    for subject, body in re.findall(r"'(\w+)'\s*=>\s*\[(.*?)\n\s*\],?", block, re.S):
        for lab_id, entry in re.findall(r"'([\w-]+)'\s*=>\s*\[(.*?)\]", body):
            fields = dict(re.findall(r"'(\w+)'\s*=>\s*'((?:[^'\\]|\\.)*)'", entry))
            labs.append({
                "id": lab_id,
                "subject": SUBJECT_NAMES.get(subject, subject.title()),
                "title": fields["title"].replace("\\'", "'"),
                "description": fields["description"].replace("\\'", "'"),
                "file": fields["htmlFile"],
            })
    return labs


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "zed-offline-builder"})
    with urllib.request.urlopen(request, timeout=60) as r:
        return r.read(), r.headers.get_content_type()


def vendor_path(url):
    """Where a library from `url` is stored, mirroring its address."""
    parts = urllib.parse.urlsplit(url)
    path = parts.path.strip("/") or "index"
    if not os.path.splitext(path)[1]:  # e.g. cdn.jsdelivr.net/npm/chart.js
        path += "/index.js"
    return Path("vendor") / parts.netloc / path


def vendor(url, done, failed):
    """Downloads a library, and for CSS the fonts and images it refers to."""
    if url in done:
        return done[url]
    target = vendor_path(url)
    done[url] = target
    if not (OUT / target).exists():
        try:
            data, kind = fetch(MIRRORS.get(url, url))
        except (urllib.error.URLError, OSError) as e:
            failed.append(f"{url}: {e}")
            done[url] = None
            return None
        (OUT / target).parent.mkdir(parents=True, exist_ok=True)
        (OUT / target).write_bytes(data)
    if target.suffix == ".css":
        css = (OUT / target).read_text(encoding="utf8", errors="replace")
        for ref in set(CSS_URL.findall(css)):
            vendor(urllib.parse.urljoin(url, ref), done, failed)
    return target


def localise(html_file, done, failed):
    """Points a lab's internet libraries at the downloaded copies."""
    text = html_file.read_text(encoding="utf8", errors="surrogateescape")
    changed = False
    for url in set(LIBRARY.findall(text)):
        full = "https:" + url if url.startswith("//") else url
        if any(host in urllib.parse.urlsplit(full).netloc for host in SKIP_HOSTS):
            continue
        target = vendor(full, done, failed)
        if target:
            relative = os.path.relpath(OUT / target, html_file.parent).replace(os.sep, "/")
            text = text.replace(f'"{url}"', f'"{relative}"').replace(f"'{url}'", f"'{relative}'")
            changed = True
    if changed:
        html_file.write_text(text, encoding="utf8", errors="surrogateescape")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("web", type=Path, help="checkout of elearning-v2-front-end")
    args = ap.parse_args()

    source = args.web / "public" / "public_html"
    labs = read_labs(args.web)
    missing = [lab["file"] for lab in labs if not (source / lab["file"]).exists()]
    labs = [lab for lab in labs if lab["file"] not in missing]

    # Copy everything: labs load sibling pictures, sounds and pages by name.
    vendored = OUT / "vendor"
    keep = vendored.with_name("vendor.keep")
    if vendored.exists():
        vendored.rename(keep)
    shutil.rmtree(OUT, ignore_errors=True)
    shutil.copytree(source, OUT, ignore=shutil.ignore_patterns(".DS_Store"))
    if keep.exists():
        keep.rename(vendored)  # keep earlier downloads

    done, failed = {}, []
    for page in list(OUT.rglob("*.html")) + list(OUT.rglob("*.htm")):
        if "vendor" not in page.relative_to(OUT).parts:
            localise(page, done, failed)

    (OUT / "labs.json").write_text(json.dumps(labs, indent=1, ensure_ascii=False), encoding="utf8")
    size = sum(f.stat().st_size for f in OUT.rglob("*") if f.is_file())
    print(f"{len(labs)} labs, {len([u for u, t in done.items() if t])} libraries made local, "
          f"{size / 1e6:.0f} MB in {OUT}")
    for name in missing:
        print("  lab file not found:", name)
    for line in failed:
        print("  could not download:", line)


if __name__ == "__main__":
    main()

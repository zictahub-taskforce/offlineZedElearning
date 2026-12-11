"""Tidies lesson HTML, most of it pasted from Word, so it displays the same everywhere.

Keeps what the author chose to say with it (colours, sizes, emphasis, table
shading) and drops what only makes sense in Word or the web editor: named fonts
a school computer won't have, fixed heights, and editor bookkeeping.
"""
import re

from bs4 import BeautifulSoup, Comment

# Must match FFAppConstants.mediaBaseUrl in lib/app_constants.dart.
MEDIA_BASE_URL = "https://elearningzambia.com/storage/"

STORED_FILE = re.compile(r"^.*?storage/((?:uploads|mediafiles)/[^?]*)", re.S | re.I)

KEEP_STYLES = {
    "color", "background", "background-color", "font-size", "font-weight", "font-style",
    "text-align", "text-decoration", "vertical-align", "list-style-type", "margin-left",
    "border", "border-top", "border-right", "border-bottom", "border-left", "border-color",
}
KEEP_ATTRIBUTES = {"src", "href", "width", "alt", "colspan", "rowspan", "style", "type", "start", "span"}
TABLE_TAGS = ["table", "thead", "tbody", "tfoot", "tr", "td", "th"]
MEDIA_TAGS = ["img", "video", "iframe", "table"]


def clean(html):
    if not html or "<" not in html:
        return html
    soup = BeautifulSoup(html, "html.parser")
    for comment in soup.find_all(string=lambda s: isinstance(s, Comment)):
        comment.extract()
    for tag in soup.find_all(["script", "style", "meta", "link", "xml", "o:p"]):
        tag.unwrap() if tag.name == "o:p" else tag.decompose()
    for tag in soup.find_all(True):
        _clean_attributes(tag)
    for table in soup.find_all("table"):
        if table.find_parent("table"):
            _flatten(table)  # the app can't lay out a table inside a table
    for table in soup.find_all("table"):
        _size_columns(soup, table)
    # Blank paragraphs used as spacing. Innermost first, so wrappers empty out too.
    for tag in reversed(soup.find_all(["p", "div", "span"])):
        if not tag.get_text().replace("\xa0", " ").strip() and not tag.find(MEDIA_TAGS) and not tag.find("br"):
            tag.unwrap() if tag.name == "span" else tag.decompose()
    return str(soup).strip()


def _clean_attributes(tag):
    for name in list(tag.attrs):
        if name not in KEEP_ATTRIBUTES:
            del tag[name]
    if tag.get("src"):
        stored = STORED_FILE.match(tag["src"])
        if stored and not tag["src"].startswith("data:"):
            tag["src"] = MEDIA_BASE_URL + stored[1]
            if tag.name == "iframe":  # some videos were embedded as a frame
                tag.name = "video"
    if tag.name in TABLE_TAGS and "width" in tag.attrs:
        del tag["width"]
    if "style" in tag.attrs:
        kept = []
        for declaration in tag["style"].split(";"):
            name, _, value = declaration.partition(":")
            name, value = name.strip().lower(), value.strip()
            if name in KEEP_STYLES and value:
                # Word's name for "the default text colour".
                if "windowtext" in value:
                    if name in ("color", "background", "background-color"):
                        continue
                    value = value.replace("windowtext", "black")
                kept.append(f"{name}: {value}")
        if kept:
            tag["style"] = "; ".join(kept)
        else:
            del tag["style"]


def _flatten(table):
    for part in table.find_all(["td", "th"]):
        part.name = "div"
        part.attrs = {k: v for k, v in part.attrs.items() if k == "style"}
    for part in table.find_all(["thead", "tbody", "tfoot", "tr", "colgroup"]):
        part.unwrap()
    table.name = "div"
    table.attrs = {}


def _size_columns(soup, table):
    """Share the width out by content, so tables fill the page instead of overflowing it."""
    weights = {}
    spans = {}  # column -> rows still covered by a rowspan above
    for row in table.find_all("tr"):
        column = 0
        for cell in row.find_all(["td", "th"], recursive=False):
            while spans.get(column, 0) > 0:
                spans[column] -= 1
                column += 1
            colspan = _int(cell.get("colspan"))
            for c in range(column, column + colspan):
                spans[c] = _int(cell.get("rowspan")) - 1
                weights.setdefault(c, 6)
            if colspan == 1:
                text = cell.get_text(" ", strip=True)
                longest_word = max(map(len, text.split()), default=0)
                images = [_int(i.get("width"), 300) // 9 for i in cell.find_all("img")]
                weights[column] = max([weights[column], min(len(text), 45), longest_word + 3, *images])
            column += colspan
    for old in table.find_all(["col", "colgroup"]):
        old.decompose()
    if not weights:
        table.decompose()
        return
    total = sum(weights.values())
    group = soup.new_tag("colgroup")
    for c in range(max(weights) + 1):
        group.append(soup.new_tag("col", width=f"{weights.get(c, 6) / total * 100:.2f}%"))
    table.insert(0, group)


def _int(value, default=1):
    m = re.match(r"\d+", str(value or ""))
    return max(1, int(m[0])) if m else default

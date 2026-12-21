"""Build the app's bundled SQLite database from a phpMyAdmin dump of the web platform.

    python tool/build_offline_db.py path/to/elearning.sql

Only published, non-deleted curriculum content is exported. User accounts,
answers, progress, tokens and audit logs in the dump are never read into the
output, and author ids are blanked.

The result goes to assets/sqlite_db_files/, which is gitignored.
"""
import argparse
import json
import re
import sqlite3
from pathlib import Path

from clean_html import clean  # needs: pip install beautifulsoup4

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "sqlite_db_files" / "sqlLiteElearning.db"

# The only tables read from the dump.
CONTENT_TABLES = (
    "grades", "subjects", "syllabi", "topics", "subtopics", "outcomes",
    "lessons", "lesson_phase_types", "lesson_phases", "texts", "lesson_texts",
    "media", "lesson_files", "assessments", "lesson_assessments", "questions",
)

# Drop anything that is deleted, unpublished, or only reachable through such a row.
PRUNE = [f"DELETE FROM {t} WHERE deleted_at IS NOT NULL" for t in CONTENT_TABLES] + [
    "DELETE FROM lessons WHERE status <> 3",
    "DELETE FROM syllabi WHERE grade_id NOT IN (SELECT grade_id FROM grades)"
    " OR subject_id NOT IN (SELECT subject_id FROM subjects)",
    "DELETE FROM topics WHERE syllabus_id NOT IN (SELECT syllabus_id FROM syllabi)",
    "DELETE FROM subtopics WHERE topic_id NOT IN (SELECT topic_id FROM topics)",
    "DELETE FROM outcomes WHERE subtopic_id NOT IN (SELECT subtopic_id FROM subtopics)",
    "DELETE FROM lessons WHERE outcome_id NOT IN (SELECT outcome_id FROM outcomes)",
    "DELETE FROM lesson_phases WHERE lesson_id NOT IN (SELECT lesson_id FROM lessons)",
    "DELETE FROM lesson_texts WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases)"
    " OR text_id NOT IN (SELECT text_id FROM texts)",
    "DELETE FROM lesson_files WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases)"
    " OR media_id NOT IN (SELECT media_id FROM media)",
    "DELETE FROM texts WHERE text_id NOT IN (SELECT text_id FROM lesson_texts)",
    "DELETE FROM media WHERE media_id NOT IN (SELECT media_id FROM lesson_files)",
    "DELETE FROM lesson_assessments WHERE lesson_phase_id NOT IN (SELECT lesson_phase_id FROM lesson_phases)"
    " OR assessment_id NOT IN (SELECT assessment_id FROM assessments)",
    "DELETE FROM assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM lesson_assessments)",
    "DELETE FROM questions WHERE assessment_id NOT IN (SELECT assessment_id FROM assessments)",
    "DELETE FROM assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM questions)",
    "DELETE FROM lesson_assessments WHERE assessment_id NOT IN (SELECT assessment_id FROM assessments)",
]

NORMALISE = [
    f"UPDATE {t} SET user_id = 0" for t in ("lessons", "texts", "media", "assessments")
] + [
    # Older uploads store a bare file name, but the server keeps them in mediafiles/ too.
    f"UPDATE media SET {c} = 'mediafiles/' || {c} WHERE {c} <> '' AND instr({c}, '/') = 0"
    for c in ("media_url", "media_url_480p")
] + [
    # Use the small encode of each video: it is what can realistically ship offline.
    "UPDATE media SET media_url = media_url_480p"
    " WHERE media_type LIKE 'video/%' AND media_url_480p <> ''",
]

VALUE = re.compile(r"'((?:[^'\\]|\\.|'')*)'|(NULL)|([^,()\s']+)", re.S)
ESCAPE = re.compile(r"\\(.)|''", re.S)
ESCAPES = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", "Z": "\x1a"}


def unescape(s):
    return ESCAPE.sub(lambda m: "'" if m[1] is None else ESCAPES.get(m[1], m[1]), s)


def parse_row(line):
    row = []
    for m in VALUE.finditer(line.rstrip().rstrip(";,")):
        if m[1] is not None:
            row.append(unescape(m[1]))
        elif m[2]:
            row.append(None)
        else:
            row.append(float(m[3]) if "." in m[3] else int(m[3]))
    return row


# Same aliases as normalizeQuestionType() in the web platform's AssessmentController.
QUESTION_TYPES = {
    "multiple-choice": "multiplechoice", "true_or_false": "trueorfalse", "true/false": "trueorfalse", "true-false": "trueorfalse",
    "check_list": "checklist", "multi_select": "checklist", "multiple-select": "checklist",
    "drag_and_drop": "draganddrop", "dragdrop": "draganddrop",
    "multiple_choice": "multiplechoice", "single": "multiplechoice",
    "true_false": "trueorfalse",
    "short_answer": "shortanswer", "text": "shortanswer",
    "multiple_select": "checklist",
    "fillintheblank": "fillintheblanksnew", "fill_in_the_blank": "fillintheblanksnew",
    "fill_in_blanks_new": "fillintheblanksnew",
}

def fix_json_list(raw):
    """Options and answers may be a list, a keyed object, or double-encoded. Return a clean list."""
    value = json.loads(raw) if raw else None
    if isinstance(value, str):
        value = json.loads(value)
    if isinstance(value, dict):
        value = list(value.values())
    if not isinstance(value, list):
        return None
    value = [clean(v) if isinstance(v, str) else v for v in value if v not in (None, "")]
    return json.dumps(value, ensure_ascii=False)


def fix_content(db):
    for table, key, col in (("texts", "text_id", "text_content"), ("media", "media_id", "media_description"),
                            ("lesson_phases", "lesson_phase_id", "tip"),
                            ("questions", "question_id", "question_text")):
        rows = db.execute(f"SELECT {key}, {col} FROM {table} WHERE {col} LIKE '%<%'").fetchall()
        db.executemany(f"UPDATE {table} SET {col} = ? WHERE {key} = ?", [(clean(h), k) for k, h in rows])

    rows = db.execute("SELECT question_id, question_type, options, correct_answer, words, answers"
                      " FROM questions").fetchall()
    for qid, qtype, options, correct, words, answers in rows:
        qtype = QUESTION_TYPES.get(qtype, qtype)
        if qtype in ("checklist", "fillintheblanksnew") or (
            qtype == "shortanswer" and correct and correct.startswith("[")
        ):
            correct = fix_json_list(correct)
        else:
            if correct and correct.startswith("["):  # newer rows wrap the single answer in a list
                try:
                    correct = (json.loads(correct) or [None])[0]
                except ValueError:
                    pass
            correct = clean(correct)
        db.execute("UPDATE questions SET question_type=?, options=?, correct_answer=?, words=?, answers=?"
                   " WHERE question_id=?",
                   (qtype, fix_json_list(options), correct, fix_json_list(words), fix_json_list(answers), qid))


def load(dump, db):
    """phpMyAdmin writes one row per line, so the dump can be streamed."""
    wanted = {t: [r[1] for r in db.execute(f"PRAGMA table_info({t})")] for t in CONTENT_TABLES}
    table = None
    with open(dump, encoding="utf8") as f:
        for line in f:
            m = re.match(r"INSERT INTO `(\w+)` \((.*?)\) VALUES", line)
            if m:
                table = m[1] if m[1] in wanted else None
                if table:
                    source = re.findall(r"`(\w+)`", m[2])
                    cols = [c for c in wanted[table] if c in source]
                    pick = [source.index(c) for c in cols]
                    sql = "INSERT INTO {} ({}) VALUES ({})".format(
                        table, ",".join(f"`{c}`" for c in cols), ",".join("?" * len(cols)))
                continue
            if not table or not line.startswith("("):
                continue
            row = parse_row(line)
            if len(row) != len(source):
                raise SystemExit(f"{table}: expected {len(source)} values, got {len(row)}: {line[:120]}")
            db.execute(sql, [row[i] for i in pick])
            if line.rstrip().endswith(";"):
                table = None


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("dump", type=Path, help="phpMyAdmin .sql export")
    ap.add_argument("-o", "--out", type=Path, default=OUT)
    args = ap.parse_args()

    args.out.parent.mkdir(parents=True, exist_ok=True)
    tmp = args.out.with_suffix(".tmp")
    tmp.unlink(missing_ok=True)
    db = sqlite3.connect(tmp)
    db.executescript((Path(__file__).parent / "offline_schema.sql").read_text(encoding="utf8"))
    load(args.dump, db)
    for sql in PRUNE + NORMALISE:
        db.execute(sql)
    fix_content(db)
    db.commit()
    db.execute("VACUUM")
    for t in CONTENT_TABLES:
        print(f"{t:20}{db.execute(f'SELECT COUNT(*) FROM {t}').fetchone()[0]:>7}")
    for t in ("users", "answers", "lesson_progress"):
        assert db.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] == 0
    db.close()
    tmp.replace(args.out)
    print(f"{args.out} ({args.out.stat().st_size / 1e6:.0f} MB)")


if __name__ == "__main__":
    main()

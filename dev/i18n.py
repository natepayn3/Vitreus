#!/usr/bin/env python3
"""i18n: the words of this shell, in every language it carries.

    dev/i18n.py keys              every row of every language, one per line (file, language, key, value)
    dev/i18n.py status [CODE]     how complete a language is, per file (rows, rows still equal to the
                                  English, and rows that only that language has)
    dev/i18n.py audit             the widths and starts written as numbers: the ones a longer translation breaks
    dev/i18n.py template CODE     the rows a new language needs, ready to paste: for each file that has a
                                  `translations` block, the same keys with the English as the value, so
                                  the scene never goes blank while it is being translated

The English text is the key and is never edited: a language only gives the value. The compiler does the
gatekeeping (`pleamar --check` counts the texts without a translation, and a key twice is an error).
"""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ENTRY = re.compile(r'^\s*"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*$')
OPEN = re.compile(r'^\s*translations\s+([A-Za-z_][\w]*)\s*\{\s*$')
CLOSE = re.compile(r'^\s*\}\s*$')


def scenes():
    """Every scene, catalogue and part of the shell: the files that may carry a table."""
    for base, dirs, files in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in (".git", ".atl", "odd", "docs", "node_modules")]
        for f in sorted(files):
            if f.endswith(".plm"):
                yield os.path.join(base, f)


def tables(path):
    """(language, [(line, key, value)]) for each `translations <lang> { … }` in the file."""
    out = []
    cur = None
    rows = []
    for n, line in enumerate(open(path, encoding="utf-8", errors="replace"), 1):
        m = OPEN.match(line)
        if m:
            cur, rows = m.group(1), []
            continue
        if cur is None:
            continue
        if CLOSE.match(line):
            out.append((cur, rows))
            cur, rows = None, []
            continue
        e = ENTRY.match(line)
        if e:
            rows.append((n, e.group(1), e.group(2)))
    return out


def rel(path):
    return os.path.relpath(path, ROOT)


def cmd_keys():
    for path in scenes():
        for lang, rows in tables(path):
            for _, k, v in rows:
                print(f"{rel(path)}\t{lang}\t{k}\t{v}")


def cmd_status(code=None):
    per_file = {}
    for path in scenes():
        found = {lang: rows for lang, rows in tables(path)}
        if not found:
            continue
        langs = sorted(found)
        base = "en"
        # the reference order of keys: any language that has them (they are the same set)
        for lang in langs:
            rows = found[lang]
            same = sum(1 for _, k, v in rows if v == k)
            d = per_file.setdefault(rel(path), {})
            d[lang] = (len(rows), same)
    total = {}
    print(f"{'file':52} " + "  ".join(f"{l:>14}" for l in sorted({l for d in per_file.values() for l in d})))
    for f in sorted(per_file):
        cells = []
        for lang in sorted({l for d in per_file.values() for l in d}):
            if lang in per_file[f]:
                n, same = per_file[f][lang]
                total[lang] = total.get(lang, [0, 0])
                total[lang][0] += n
                total[lang][1] += same
                cells.append(f"{n:>5} ({same:>4} en)")
            else:
                cells.append(" " * 14)
        print(f"{f:52} " + "  ".join(cells))
    print()
    for lang in sorted(total):
        n, same = total[lang]
        print(f"{lang}: {n} rows, {same} still written as the English")
    if code and code not in total:
        print(f"\n{code}: no rows yet — `dev/i18n.py template {code}` writes them")


def cmd_template(code):
    for path in scenes():
        found = {lang: rows for lang, rows in tables(path)}
        if not found:
            continue
        # the keys of any language there is (they are the same); the values come from one of them
        src = "es" if "es" in found else sorted(found)[0]
        rows = found[src]
        if code in found:
            print(f"//  {rel(path)}: {code} already has {len(found[code])} rows — skipped")
            continue
        indent = "    " if "lang/" in rel(path) else None
        block = [f"    translations {code} {{"]
        for _, k, _v in rows:
            block.append(f'        "{k}" = "{k}"')
        block.append("    }")
        print(f"//  {rel(path)} — {len(rows)} rows ({src} → {code})")
        print("\n".join(block))
        print()



AUDIT_WIDTH = re.compile(r'(?:text|input)[^{]*\{[^}]*?width:\s*([\d.]+)\s*\*\s*(cu|pu|pw)')
AUDIT_LINE = re.compile(r'line \{ from: (sl|spx) \+ ([\d.]+) \* (pu|pw)')
AUDIT_TEXT = re.compile(r'text "((?:[^"\\]|\\.){2,})"')


def cmd_audit():
    """The places where a width or a start is a NUMBER: those are measured for the English words, and a
    translation longer than them pokes out or gets clipped. A measured one (`width: (measure)`) is not listed."""
    for path in scenes():
        for n, line in enumerate(open(path, encoding="utf-8", errors="replace"), 1):
            w = AUDIT_WIDTH.search(line)
            t = AUDIT_TEXT.search(line)
            if w and t:
                print(f"{rel(path)}:{n}  text {t.group(1)[:40]!r} width {w.group(1)}*{w.group(2)}")
            elif AUDIT_LINE.search(line):
                l = AUDIT_LINE.search(line)
                print(f"{rel(path)}:{n}  line starts at {l.group(1)} + {l.group(2)}*{l.group(3)}")


def main(argv):
    if len(argv) < 2 or argv[1] not in ("keys", "status", "template", "audit"):
        print(__doc__)
        return 2
    if argv[1] == "keys":
        cmd_keys()
    elif argv[1] == "audit":
        cmd_audit()
    elif argv[1] == "status":
        cmd_status(argv[2] if len(argv) > 2 else None)
    else:
        if len(argv) < 3:
            print("template needs a language code, as in: dev/i18n.py template fr")
            return 2
        cmd_template(argv[2])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

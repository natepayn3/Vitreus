#!/usr/bin/env python3
"""i18n: the words of this shell, in every language it carries.

    dev/i18n.py keys              every row of every language, one per line (file, language, key, value)
    dev/i18n.py status [CODE]     how complete a language is, per file (rows, rows still equal to the
                                  English, and rows that only that language has)
    dev/i18n.py audit             the widths and starts written as numbers: the ones a longer translation breaks
    dev/i18n.py template CODE     start a new language: writes lang/CODE/, one file for each file of lang/es/,
                                  with the same keys and the English as the value (so `status` counts what is
                                  left), and then the lists below. A file that is already there is left alone.
    dev/i18n.py imports           write the lists of languages again: lang/<scene>.plm, one for each scene, which
                                  imports that scene's file of every language folder there is. Run it after a
                                  language's folder or one of its files is added or taken away.

A language is a folder: lang/<code>/ (the code is the session's: es, fr, pt_br). In it, ui*.plm are the shell's own
words (vitreus.plm) and every other file is the separate scene of that name (files.plm is files/files.plm). No scene
is edited to add one: each scene imports its list, lang/<scene>.plm, and the scene starts in the session's language
by itself (LC_ALL, LC_MESSAGES, LANG). The add-ons carry their words inside their own file, so they travel alone.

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


LANG = os.path.join(ROOT, "lang")
CODE = re.compile(r'^[a-z]{2,3}(_[a-z0-9]{2,8})?$')
LIBRARY = re.compile(r'^(\s*library\s+)([A-Za-z_]\w*)', re.M)


def languages():
    """The language folders there are: lang/<code>/ with a .plm in it."""
    if not os.path.isdir(LANG):
        return []
    return sorted(d for d in os.listdir(LANG)
                  if CODE.match(d) and os.path.isdir(os.path.join(LANG, d))
                  and any(f.endswith(".plm") for f in os.listdir(os.path.join(LANG, d))))


def camel(text):
    return "".join(w[:1].upper() + w[1:] for w in re.split(r'[^A-Za-z0-9]+', text) if w)


def cmd_imports():
    """lang/<scene>.plm for each scene: a library with nothing in it but the imports of that scene's file in every
    language. ui*.plm are the shell's (lang/vitreus.plm); any other name is the scene of that name."""
    lists = {}
    for code in languages():
        for f in sorted(os.listdir(os.path.join(LANG, code))):
            if f.endswith(".plm"):
                scene = "vitreus" if f.startswith("ui") else f[:-4]
                lists.setdefault(scene, []).append(f"{code}/{f}")
    for f in sorted(os.listdir(LANG)):
        if f.endswith(".plm") and f[:-4] not in lists:
            print(f"lang/{f}: no language has a file for it any more; it is left as it was (take it away by hand, with its import)")
    changed = 0
    for scene, files in sorted(lists.items()):
        text = (f"//  Written by `dev/i18n.py imports`: do not edit. The words of {scene} in every language there is, one folder a\n"
                f"//  language (lang/<code>/). The scene imports this file alone, so a new language changes no scene.\n"
                + "".join(f'import "{p}"\n' for p in files)
                + f"library Lang{camel(scene)} {{\n}}\n")
        path = os.path.join(LANG, scene + ".plm")
        old = open(path, encoding="utf-8").read() if os.path.exists(path) else None
        if old != text:
            with open(path, "w", encoding="utf-8") as out:
                out.write(text)
            changed += 1
            print(f"lang/{scene}.plm: {len(files)} file(s)" + ("" if old is not None else "  (new: the scene must import it)"))
    print(f"{len(languages())} language(s): {', '.join(languages()) or 'none'}; {changed} list(s) written")
    return 0


def cmd_template(code):
    if not CODE.match(code):
        print(f"{code}: a language's code is the session's, in small letters: es, fr, pt_br")
        return 2
    src = os.path.join(LANG, "es")
    dest = os.path.join(LANG, code)
    os.makedirs(dest, exist_ok=True)
    for f in sorted(os.listdir(src)):
        if not f.endswith(".plm"):
            continue
        if os.path.exists(os.path.join(dest, f)):
            print(f"lang/{code}/{f}: already there — left alone")
            continue
        out, rows = [], 0
        for line in open(os.path.join(src, f), encoding="utf-8"):
            e = ENTRY.match(line)
            if e:
                indent = line[:len(line) - len(line.lstrip())]
                out.append(f'{indent}"{e.group(1)}" = "{e.group(1)}"\n')
                rows += 1
            elif OPEN.match(line):
                out.append(re.sub(r'translations\s+\w+', f"translations {code}", line))
            elif LIBRARY.match(line):
                # a library's name is its own: the language's code in place of the Spanish one's
                out.append(LIBRARY.sub(lambda m: m.group(1) + camel(code) + re.sub(r'^Es', '', m.group(2)), line))
            elif line.lstrip().startswith("//  The Spanish of"):
                out.append(line.replace("The Spanish of", f"The words of the language `{code}` for"))
            else:
                out.append(line)
        with open(os.path.join(dest, f), "w", encoding="utf-8") as o:
            o.writelines(out)
        print(f"lang/{code}/{f}: {rows} rows, the English as the value")
    return cmd_imports()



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
    if len(argv) < 2 or argv[1] not in ("keys", "status", "template", "audit", "imports"):
        print(__doc__)
        return 2
    if argv[1] == "keys":
        cmd_keys()
    elif argv[1] == "audit":
        cmd_audit()
    elif argv[1] == "imports":
        return cmd_imports()
    elif argv[1] == "status":
        cmd_status(argv[2] if len(argv) > 2 else None)
    else:
        if len(argv) < 3:
            print("template needs a language code, as in: dev/i18n.py template fr")
            return 2
        return cmd_template(argv[2])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

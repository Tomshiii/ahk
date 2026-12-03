import re, csv, sys, math, pickle, pathlib, collections

ROOT = pathlib.Path(r"C:\Program Files\Adobe\Adobe After Effects 2027")
OUT_DIR = pathlib.Path.cwd()          # files are written to the current working directory
args = [a for a in sys.argv[1:] if not a.startswith('--')]
if len(args) > 0: ROOT = pathlib.Path(args[0])
if len(args) > 1: OUT_DIR = pathlib.Path(args[1])
RESCAN = '--rescan' in sys.argv
CACHE = OUT_DIR / 'scan_cache.pkl'
DE_PATH = ROOT / "Support Files" / "Dictionaries" / "de_DE" / "after_effects_de_DE.dat"
EXTRA = []   # optional extra en_US dictionaries (quoted "key=value" lines)

BIN = {'.exe', '.dll', '.aex', '.prm'}
TXT = {'.jsx', '.js', '.mjs', '.jsxinc', '.json', '.xml', '.txt', '.html', '.htm', '.strings', '.dat'}
MAX_SIZE = 300 * 1024 * 1024

# value window: up to NUL or right before the next "$$$/" key (so entries never swallow each other)
KEY8 = rb'\$\$\$/[\x20-\x7e]{3,200}?='
RE8 = re.compile(KEY8 + rb'(?:(?!\$\$\$/)[^\x00]){1,3000}')
RE16 = re.compile(
    rb'\$\x00\$\x00\$\x00/\x00(?:[\x20-\x7e]\x00){3,200}?=\x00'
    rb'(?:(?!\$\x00\$\x00\$\x00/\x00)(?:[\x01-\xff]\x00|[\x00-\xff][\x01-\xff])){1,3000}')

def find_unescaped(s, q, start=0):
    i = start
    while i < len(s):
        if s[i] == '\\': i += 2; continue
        if s[i] == q: return i
        i += 1
    return -1

def quoted(v, q):
    """value of a quote-delimited string literal; joins adjacent literals ("a" \n "b")."""
    out, i = [], 0
    while True:
        j = find_unescaped(v, q, i)
        if j < 0: out.append(v[i:]); break
        out.append(v[i:j])
        m = re.match(r'\s*' + re.escape(q), v[j + 1:])
        if not m: break
        i = j + 1 + m.end()
    return ''.join(out)

def parened(v):
    depth = 0
    for i, c in enumerate(v):
        if c == '(': depth += 1
        elif c == ')':
            depth -= 1
            if depth < 0: return v[:i]
    return v

def nl(v): return v.replace('\r\n', '\\n').replace('\n', '\\n').replace('\r', '\\n')

def extract(v, pre, text_mode):
    if pre in ('"', "'"):
        v = quoted(v, pre)
    elif pre == '(':
        v = parened(v)
        v = v.split('</', 1)[0]
    elif pre == '>' or text_mode:
        v = v.split('</', 1)[0]
        if text_mode: v = re.split(r'[\r\n]', v, maxsplit=1)[0]
        v = re.sub(r'"\s*,?\s*$', '', v)
    else:
        v = re.sub(r'"\s*(?:,|\r?\n)\s*"?\s*$', '', v)   # table junk:  ",  or  "<newline>"
    return nl(v).rstrip('\x00')

# ---------- scanning ----------
def scan():
    cands = collections.defaultdict(dict)    # key -> {value: source}
    for p in ROOT.rglob('*'):
        if not p.is_file() or 'Dictionaries' in p.relative_to(ROOT).parts: continue
        ext = p.suffix.lower()
        if ext not in BIN and ext not in TXT: continue
        try:
            if p.stat().st_size > MAX_SIZE: continue
            data = p.read_bytes()
        except OSError: continue
        src, text_mode = str(p.relative_to(ROOT)), ext in TXT
        for m in RE8.finditer(data):
            pre = chr(data[m.start() - 1]) if m.start() else '\0'
            k, v = m.group().decode('utf-8', 'replace').split('=', 1)
            v = extract(v, pre, text_mode)
            if v and len(cands[k]) < 8: cands[k].setdefault(v, src)
        for m in RE16.finditer(data):
            pre = chr(data[m.start() - 2]) if m.start() > 1 and data[m.start() - 1] == 0 else '\0'
            k, v = m.group().decode('utf-16le', 'replace').split('=', 1)
            v = extract(v, pre, False)
            if v and len(cands[k]) < 8: cands[k].setdefault(v, src)
    return {k: dict(v) for k, v in cands.items()}

# ---------- choosing the best candidate (German is only used as a sanity reference) ----------
PH = re.compile(r'@\d|\^\^?L?\d|%[sdlf]')
def ph(s): return sorted(x.replace('^^', '^').replace('^L', '^') for x in PH.findall(s))
JUNK = re.compile(r'(?:\\*"\s*[,)]|\)?\s*(?:\\n)*\s*</).*$', re.S)
TAIL = re.compile(r'\\*"\s*[,)]?\s*$|\\+\s*$')

def flags(v, de):
    f = 0
    if re.search(r'</[A-Za-z]', v): f += 1
    if re.search(r'\\*"\s*[,)]\s*$', v) or re.search(r'\\+\s*$', v): f += 1
    if len(v) > 120 and len(v) > 2.5 * len(de): f += 1
    if re.search(r'\bidentifier:|@align_|@place_', v): f += 1
    return f

def variants(v):
    out = {v}
    t = JUNK.sub('', v)
    if t != v and t.strip(): out.add(t.rstrip())
    t2 = TAIL.sub('', v)
    if t2 != v and t2.strip(): out.add(t2)
    return out

def score(v, de):
    return (ph(v) == ph(de), -flags(v, de), -abs(math.log((len(v) + 4) / (len(de) + 4))))

def choose(cands, de):
    pool = set()
    for c in cands: pool |= variants(c)
    return max(pool, key=lambda v: score(v, de))


# ---------- source form -> dictionary form ----------
# The strings in the binaries are in Adobe's *source* form. Measured against the German file
# (28,395 pairs), these conversions raise structural agreement from 98.5% to 99.5%.
COMMENT = re.compile(r'(?:\{\{\*COMMENT\*\}\}|#\{comment\})\s*(.*)$', re.S)
def split_comment(v):
    m = COMMENT.search(v)
    return (v[:m.start()], m.group(1).strip()) if m else (v, '')

def to_dictionary_form(v):
    return (v.replace('^^', '^').replace('#{copy}', '\u00a9')
             .replace('#{cr}', '\\r').replace('#{lf}', '\\n'))

if __name__ == '__main__':
    if CACHE.exists() and not RESCAN:
        cands = pickle.load(open(CACHE, 'rb')); print('loaded scan cache (use --rescan to rescan)')
    else:
        cands = scan(); OUT_DIR.mkdir(parents=True, exist_ok=True)
        pickle.dump(cands, open(CACHE, 'wb'))
    de = {}
    for line in DE_PATH.read_text(encoding='utf-8-sig').splitlines():
        m = re.match(r'^"(\$\$\$/?[^=]+)=(.*)"$', line)
        if m: de[m.group(1).replace('$$$AE/', '$$$/AE/')] = m.group(2)
    for path in EXTRA:
        pp = pathlib.Path(path)
        if not pp.is_file(): print('skipping missing file:', path); continue
        for line in pp.read_bytes().decode('utf-8-sig').split('\r\n'):
            m = re.match(r'^"(\$\$\$/?[^=]+)=(.*)"$', line)
            if m and m.group(1) in de and m.group(1) not in cands:
                cands[m.group(1)] = {m.group(2): 'extra:' + pp.name}

    en_lines, src_lines, comments, missing, review = [], [], [], [], []
    for k, d in de.items():
        if k not in cands: missing.append(k); continue
        raw = choose(list(cands[k]), d)
        esc = lambda x: re.sub(r'(?<!\\)"', r'\\"', x)    # same escaping as the German file
        src_lines.append(f'"{k}={esc(raw)}"')
        v, note = split_comment(raw)
        v = esc(to_dictionary_form(v))
        if note: comments.append((k, note))
        en_lines.append(f'"{k}={v}"')
        why = []
        if ph(v) != ph(d): why.append('placeholders')
        if flags(v, d): why.append('junk?')
        r = (len(v) + 4) / (len(d) + 4)
        if r > 3 or r < 0.25: why.append('length')
        if why: review.append((k, v[:200], d[:200], '; '.join(why), len(cands[k])))
    (OUT_DIR / 'after_effects_en_US.dat').write_bytes(
        b'\xef\xbb\xbf' + '\r\n'.join(en_lines).encode('utf-8') + b'\r\n')
    (OUT_DIR / 'after_effects_en_US.source.dat').write_bytes(
        b'\xef\xbb\xbf' + '\r\n'.join(src_lines).encode('utf-8') + b'\r\n')
    with open(OUT_DIR / 'en_translator_comments.csv', 'w', newline='', encoding='utf-8-sig') as f:
        w = csv.writer(f); w.writerow(['key', 'comment']); w.writerows(comments)
    (OUT_DIR / 'en_missing_keys.txt').write_text('\n'.join(missing), encoding='utf-8')
    with open(OUT_DIR / 'en_review.csv', 'w', newline='', encoding='utf-8-sig') as f:
        w = csv.writer(f); w.writerow(['key', 'en', 'de', 'why', 'n_candidates']); w.writerows(review)
    print(f'wrote {len(en_lines)} entries ({len(comments)} with translator comments split out); {len(missing)} keys have no English; {len(review)} flagged for review')
    print('review reasons:', collections.Counter(x for r in review for x in r[3].split('; ')).most_common())
    print('missing by namespace:', collections.Counter(k.split('/')[1] for k in missing if k.count('/') > 1).most_common(8))
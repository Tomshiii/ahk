"""Usage: py ps_strings.py "<Photoshop folder>" "<output .csv or folder>" [translated tw10428 .dat]
CSV columns: key, English, translation, source file."""
import csv, pathlib, re, sys

TEXT = {".exv", ".eve", ".adm", ".jsx", ".js", ".json", ".xml"}
KEY = rb"(\$\$\$/[^=\x00-\x1f\"']+)="
QUOTED = re.compile(rb"([\"'])" + KEY + rb"((?:\\.|(?!\1)[^\\\r\n])*)\1")
BINARY = re.compile(KEY + rb"([^\x00]*)")  # compiled strings end at a null byte
TAIL = re.compile(r"""\)</\w+>.*|["']\)?[ \t]*[,;]?[ \t]*\r?\n.*""", re.S)  # trailing code or XML

if len(sys.argv) < 3:
    sys.exit(__doc__)
root = pathlib.Path(sys.argv[1])
if not root.is_dir():
    sys.exit(f"Not a folder: {root}")
dest = pathlib.Path(sys.argv[2])
if dest.is_dir():
    dest = dest / "photoshop_strings.csv"
dest.parent.mkdir(parents=True, exist_ok=True)

def decode(b):
    return b.decode("utf-8", "replace")

en = {}
for f in root.rglob("*"):
    if not f.is_file() or f.suffix.lower() == ".dat":
        continue
    try:
        data = f.read_bytes()
    except OSError as e:
        print("skipped", f, e)
        continue
    if f.suffix.lower() in TEXT:
        found = [m.group(2, 3) for m in QUOTED.finditer(data)]
    else:
        found = BINARY.findall(data)
    for k, v in found:
        en.setdefault(decode(k), (TAIL.sub("", decode(v)), f.name))

other = {}
if len(sys.argv) > 3:
    raw = pathlib.Path(sys.argv[3]).read_bytes()
    enc = "utf-16" if raw[:2] in (b"\xff\xfe", b"\xfe\xff") else "utf-8-sig"
    other = dict(re.findall(r'^"(\$\$\$/[^=]+)=(.*)"\r?$', raw.decode(enc), re.M))

with open(dest, "w", newline="", encoding="utf-8-sig") as out:
    w = csv.writer(out)
    w.writerow(["key", "english", "translation", "source"])
    for k, (v, src) in sorted(en.items()):
        w.writerow([k, v, other.get(k, ""), src])
print(len(en), "strings written to", dest)

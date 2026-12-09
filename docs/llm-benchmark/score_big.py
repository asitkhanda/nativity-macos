import json, glob, os, re, sys
S = os.path.dirname(os.path.abspath(__file__))
def words(s): return [w for w in re.split(r"[^\w']+", s.lower()) if w]
def faithful(out, original):  # same rule as DictationPolish.faithful in the app
    a, b = words(original), words(out)
    if not b or len(b) > len(a) + 2 or len(b) * 2 < len(a): return False
    said = set(a); strange = sum(1 for w in b if w not in said)
    return strange <= max(1, len(b) * 0.15)
def hit(rx, out):
    cs = rx.startswith("CS:"); rx = rx[3:] if cs else rx
    return re.search(rx, out.strip(), 0 if cs else re.I | re.M) is not None
def check(r):
    out = r["text"]
    ok_must = all(hit(x, out) for x in r["must"]); ok_not = not any(hit(x, out) for x in r["mustnot"])
    return ok_must and ok_not, ok_must, ok_not
kinds = ["filler", "stutter", "correction", "trap", "number", "name", "command", "clean", "short", "long", "tech"]
print(f"{'model':34}{'GB':>4}{'ALL':>7}" + "".join(f"{k[:6]:>8}" for k in kinds) + f"{'s/clip':>8}")
fails = {}
for f in sorted(glob.glob(os.path.join(S, "results-dictation-big", "*.json"))):
    R = json.load(open(f)); name = R["repo"].split("/")[-1]; rows = R["dictation"]
    res = [(r, check(r)) for r in rows]
    tot = sum(c[0] for _, c in res)
    cells = []
    for k in kinds:
        g = [c for r, c in res if r["kind"] == k]; cells.append(f"{sum(c[0] for c in g)}/{len(g)}")
    print(f"{name[:34]:34}{R['size_gb']:4.1f}{tot:4d}/{len(rows):<3}" + "".join(f"{c:>8}" for c in cells) + f"{sum(r['total'] for r in rows)/len(rows):8.2f}")
    fails[name] = [(r["id"], r["input"], r["text"]) for r, c in res if not c[0]]
if "-v" in sys.argv:
    for n, fl in fails.items():
        print(f"\n=== {n}: {len(fl)} failures")
        for i, raw, out in fl: print(f"  [{i}] {raw[:70]}\n       -> {out[:110]!r}")

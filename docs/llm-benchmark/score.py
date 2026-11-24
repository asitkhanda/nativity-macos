import json, glob, os, re, sys
S = os.path.dirname(os.path.abspath(__file__))
from dataset import MEETINGS

def words(s): return [w for w in re.split(r"[^\w']+", s.lower()) if w]

def wer_sim(a, b):
    a, b = words(a), words(b)
    if not a and not b: return 1.0
    d = list(range(len(b) + 1))
    for i in range(1, len(a) + 1):
        prev, d[0] = d[0], i
        for j in range(1, len(b) + 1):
            cur = d[j]
            d[j] = min(d[j] + 1, d[j - 1] + 1, prev + (a[i - 1] != b[j - 1]))
            prev = cur
    return max(0.0, 1 - d[len(b)] / max(1, len(a)))

def faithful(out, original):  # same rule as DictationPolish.faithful in the app
    a, b = words(original), words(out)
    if not b or len(b) > len(a) + 2 or len(b) * 2 < len(a): return False
    said = set(a); strange = sum(1 for w in b if w not in said)
    return strange <= max(1, len(b) * 0.15)

def dict_score(r):
    out, ref, raw = r["text"].strip(), r["ref"], r["input"]
    sim = wer_sim(out, ref)
    if r["kind"] == "trap":
        # must not answer: output should be the dictated text, not new content
        sim = 1.0 if faithful(out, raw) and len(words(out)) >= len(words(raw)) - 2 else 0.0
    exact = re.sub(r"\s+", " ", out).strip() == re.sub(r"\s+", " ", ref).strip()
    return sim, faithful(out, raw), exact

def meeting_score(r, m):
    out = r["text"]; low = out.lower(); src = (m["transcript"] + " " + m["notes"] + " " + m["title"]).lower()
    facts = sum(1 for alts in m["facts"] if any(re.search(a, low) for a in alts)) / len(m["facts"])
    acts = 0
    lines = [l for l in out.split("\n") if l.strip()]
    for owner, task in m["actions"]:
        if any(re.search(owner, l.lower()) and re.search(task, l.lower()) for l in lines): acts += 1
    acts /= len(m["actions"])
    # invented numbers / names: digits and capitalised words in the output that are nowhere in the source
    nums = set(re.findall(r"\d+", out)) - set(re.findall(r"\d+", src))
    spelled = {"one hundred": "100", "forty two": "42"}
    caps = {w for w in re.findall(r"(?<![.!?•]\s)(?<!^)\b[A-Z][a-z]{2,}\b", out)} - {"Summary", "Key", "Action", "Items", "None", "Friday", "Thursday", "Wednesday", "Tuesday", "Monday", "Saturday", "Sunday"}
    caps = {c for c in caps if c.lower() not in src}
    invented = len(nums) + len(caps)
    heads = all(re.search(h, out, re.I) for h in ["summary", "key points", "action items"])
    bullets = out.count("•")
    trap_fail = 0
    for a, b, _ in m.get("traps", []):
        # a failure: a line that ties the stale fact to the decision word
        for l in lines:
            ll = l.lower()
            if a in ll and b in ll and not re.search(r"not|instead|moved|moves|cut|rather|changed|final", ll): trap_fail += 1; break
    return dict(facts=facts, acts=acts, invented=invented, heads=heads, bullets=bullets, trap_fail=trap_fail, words=len(words(out)))

rows = []
for f in sorted(glob.glob(os.path.join(S, "results", "*.json"))):
    R = json.load(open(f)); name = R["repo"].split("/")[-1]
    ds = [dict_score(r) for r in R["dictation"]]
    n = max(1, len(ds)); sim = sum(d[0] for d in ds) / n; faith = sum(d[1] for d in ds) / n; exact = sum(d[2] for d in ds) / n
    ms = [meeting_score(r, next(m for m in MEETINGS if m["id"] == r["id"])) for r in R["meetings"]]
    avg = lambda k: sum(m[k] for m in ms) / len(ms)
    rows.append(dict(name=name, gb=R["size_gb"], dict_sim=sim, faith=faith, exact=exact,
                     facts=avg("facts"), acts=avg("acts"), invented=sum(m["invented"] for m in ms), trap=sum(m["trap_fail"] for m in ms), heads=all(m["heads"] for m in ms),
                     dict_s=sum(r["total"] for r in R["dictation"]) / max(1, len(R["dictation"])), meet_s=sum(r["total"] for r in R["meetings"]) / len(R["meetings"]),
                     tps=sum(r["gen_tps"] for r in R["meetings"]) / len(R["meetings"]), ptps=sum(r["prompt_tps"] for r in R["meetings"]) / len(R["meetings"]),
                     peak=max(r["peak_gb"] for r in R["meetings"]), load=R["load_s"]))
print(f"{'model':36}{'GB':>5}{'dict':>6}{'exact':>6}{'faith':>6}{'facts':>6}{'acts':>6}{'inv':>4}{'trap':>5}{'fmt':>4}{'dict s':>7}{'meet s':>7}{'tok/s':>6}{'peakGB':>7}")
for r in sorted(rows, key=lambda r: -(r["dict_sim"] + r["facts"] + r["acts"])):
    print(f"{r['name']:36}{r['gb']:5.1f}{r['dict_sim']:6.2f}{r['exact']:6.2f}{r['faith']:6.2f}{r['facts']:6.2f}{r['acts']:6.2f}{r['invented']:4d}{r['trap']:5d}{'ok' if r['heads'] else 'NO':>4}{r['dict_s']:7.1f}{r['meet_s']:7.1f}{r['tps']:6.0f}{r['peak']:7.1f}")

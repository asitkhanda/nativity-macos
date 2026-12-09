import json, glob, os, sys
S = os.path.dirname(os.path.abspath(__file__))
sys.argv = sys.argv[:1]
import importlib.util
# reuse dict_score from score.py without running its table
src = open(os.path.join(S, "score.py")).read().split("rows = []")[0]
ns = {"__file__": os.path.join(S, "score.py")}; exec(src, ns)
dict_score = ns["dict_score"]
print(f"{'model':36}{'GB':>5}{'dict':>6}{'exact':>6}{'faith':>6}{'traps ok':>9}{'corr ok':>8}{'s/clip':>7}")
for f in sorted(glob.glob(os.path.join(S, "results-dictation", "*.json")) + glob.glob(os.path.join(S, "results", "Qwen3.5-*.json"))):
    R = json.load(open(f)); name = R["repo"].split("/")[-1]
    ds = [(r, dict_score(r)) for r in R["dictation"]]
    n = len(ds)
    traps = [d for r, d in ds if r["kind"] == "trap"]; corr = [d for r, d in ds if r["kind"] == "correction"]
    print(f"{name:36}{R['size_gb']:5.1f}{sum(d[0] for _, d in ds)/n:6.2f}{sum(d[2] for _, d in ds)/n:6.2f}{sum(d[1] for _, d in ds)/n:6.2f}"
          f"{sum(1 for d in traps if d[0] == 1.0)}/{len(traps):<7}{sum(1 for d in corr if d[0] >= 0.99)}/{len(corr):<6}{sum(r['total'] for r in R['dictation'])/n:7.1f}")

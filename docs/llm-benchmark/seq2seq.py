import sys, os, json, time, re, shutil
S = os.path.dirname(os.path.abspath(__file__))
os.environ["HF_HOME"] = os.path.join(S, "hf2")
from dataset import MEETINGS
import torch
from transformers import AutoTokenizer, AutoModelForSeq2SeqLM
repo = sys.argv[1]; name = repo.split("/")[-1]
tok = AutoTokenizer.from_pretrained(repo); model = AutoModelForSeq2SeqLM.from_pretrained(repo).eval()
size_mb = sum(p.numel() for p in model.parameters()) * 4 / 1e6
res = dict(repo=repo, size_gb=size_mb / 1000, dictation=[], meetings=[], load_s=0)
for m in MEETINGS:
    text = m["transcript"]
    prefix = "summarize: " if "t5" in repo.lower() else ""
    # these models read ~512-1024 tokens, so a long transcript is cut into pieces, each summarised, then joined (how it would have to ship)
    words = text.split(); pieces = [" ".join(words[i:i + 300]) for i in range(0, len(words), 300)]
    t0 = time.time(); outs = []
    for piece in pieces:
        ids = tok(prefix + piece, return_tensors="pt", truncation=True, max_length=1024)
        with torch.no_grad(): out = model.generate(**ids, max_new_tokens=110, num_beams=4, no_repeat_ngram_size=3)
        outs.append(tok.decode(out[0], skip_special_tokens=True))
    summary = " ".join(outs)
    res["meetings"].append(dict(id=m["id"], text="Summary\n" + summary + "\n\nKey points\n\nAction items\n", total=time.time() - t0, gen_tps=0, prompt_tps=0, peak_gb=0))
    print(name, m["id"], f"{time.time() - t0:.1f}s", flush=True)
os.makedirs(os.path.join(S, "results"), exist_ok=True)
json.dump(res, open(os.path.join(S, "results", name + ".json"), "w"), indent=1)
shutil.rmtree(os.path.join(S, "hf2"), ignore_errors=True)

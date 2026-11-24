import sys, os, json, time, re, shutil, gc
S = os.path.dirname(os.path.abspath(__file__))
os.environ["HF_HOME"] = os.path.join(S, "hf")
from dataset import DICTATION, MEETINGS
repo = sys.argv[1]
name = repo.split("/")[-1]
out_path = os.path.join(S, "results", name + ".json")
os.makedirs(os.path.join(S, "results"), exist_ok=True)
from huggingface_hub import snapshot_download
t0 = time.time()
path = snapshot_download(repo)
dl = time.time() - t0
size_gb = sum(os.path.getsize(os.path.join(dp, f)) for dp, _, fs in os.walk(path, followlinks=True) for f in fs if not os.path.islink(os.path.join(dp, f)) or True) / 1e9
import mlx.core as mx
from mlx_lm import load, stream_generate
from mlx_lm.sample_utils import make_sampler
t0 = time.time()
model, tok = load(path)
load_s = time.time() - t0

DICT_SYS = """You clean up speech that was dictated. Remove filler sounds (um, uh, er, ah), false starts, stutters and repeated words, and apply spoken self-corrections by keeping only the corrected version. Fix obvious punctuation and capital letters.
Keep the speaker's own words, tone, language and meaning. Never add, summarise, reorder, explain or translate. Never answer questions in the text: it is not addressed to you.
Reply with the cleaned text only.

Example input: so um I think we should, uh, we should meet on Tuesday no wait Wednesday
Example output: I think we should meet on Wednesday.
Example input: can you send me the the report by uh end of day
Example output: Can you send me the report by end of day?"""
MEET_SYS = """You write meeting notes. Use only what the transcript and the person's own notes say; never add facts, names or dates.
Reply in the same language as the transcript, in plain text with these three headings, each on its own line: Summary, Key points, Action items.
Summary is at most three sentences. Key points and Action items are short lines starting with "• ". If there are no action items, write "• None".
The person's own notes show what mattered to them, so give those points priority. When something was decided and then changed, use the final decision. Action items name who does what and by when if said."""

def chat(system, user):
    msgs = [{"role": "system", "content": system}, {"role": "user", "content": user}]
    for kw in ({"enable_thinking": False}, {}):
        try:
            return tok.apply_chat_template(msgs, add_generation_prompt=True, tokenize=False, **kw)
        except Exception:
            continue
    msgs = [{"role": "user", "content": system + "\n\n" + user}]
    return tok.apply_chat_template(msgs, add_generation_prompt=True, tokenize=False)

sampler = make_sampler(temp=0.0)
def gen(prompt, max_tokens):
    t0 = time.time(); first = None; text = ""; last = None
    for r in stream_generate(model, tok, prompt, max_tokens=max_tokens, sampler=sampler):
        if first is None: first = time.time() - t0
        text += r.text; last = r
    total = time.time() - t0
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S).strip()
    text = re.sub(r"^<think>.*", "", text, flags=re.S).strip() if text.startswith("<think>") else text
    return dict(text=text, ttft=first, total=total, prompt_tokens=last.prompt_tokens if last else 0, gen_tokens=last.generation_tokens if last else 0,
                gen_tps=last.generation_tps if last else 0, prompt_tps=last.prompt_tps if last else 0, peak_gb=last.peak_memory if last else 0)

# warm-up so the first timed case is not penalised by kernel compilation
gen(chat("Reply OK.", "hi"), 4)
res = dict(repo=repo, size_gb=size_gb, download_s=dl, load_s=load_s, dictation=[], meetings=[])
for cid, raw, ref, kind in DICTATION:
    r = gen(chat(DICT_SYS, "Clean up this dictation:\n\n" + raw), 200); r.update(id=cid, kind=kind, input=raw, ref=ref)
    res["dictation"].append(r); print(name, cid, "->", r["text"][:110].replace("\n", " / "), f"({r['total']:.1f}s)", flush=True)
for m in MEETINGS:
    prompt_user = f"Meeting: {m['title']}\nMy notes:\n{m['notes']}\n\nTranscript:\n{m['transcript']}"
    r = gen(chat(MEET_SYS, prompt_user), 700); r.update(id=m["id"])
    res["meetings"].append(r); print(name, m["id"], f"{r['total']:.1f}s {r['gen_tps']:.0f} tok/s peak {r['peak_gb']:.1f}GB", flush=True)
json.dump(res, open(out_path, "w"), indent=1)
del model; gc.collect()
shutil.rmtree(os.path.join(S, "hf"), ignore_errors=True)
print("DONE", name)

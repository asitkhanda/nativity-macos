"""Dictation-only benchmark with a per-model prompt adapter.

Specialist clean-up models are fine-tuned on one exact prompt, so run.py's generic
prompt is unfair to them. Usage: python run_dictation.py <hf repo> <adapter>
adapters: generic | simplewords | spokenly | muesli | lfm3 (lfm3 loads through mlx-vlm)
"""
import sys, os, json, time, re, shutil, gc, glob
S = os.path.dirname(os.path.abspath(__file__))
os.environ["HF_HOME"] = os.path.join(S, "hf")
from dataset import DICTATION
BIG = os.environ.get("DSET") == "big"
if BIG:
    from dataset2 import CASES
repo, adapter = sys.argv[1], sys.argv[2]
name = repo.split("/")[-1]
os.makedirs(os.path.join(S, "results-dictation"), exist_ok=True)
out_path = os.path.join(S, "results-dictation-big" if BIG else "results-dictation", name + ".json")
os.makedirs(os.path.dirname(out_path), exist_ok=True)
from huggingface_hub import snapshot_download
t0 = time.time(); path = snapshot_download(repo); dl = time.time() - t0
size_gb = sum(os.path.getsize(f) for f in glob.glob(path + "/**/*", recursive=True) if os.path.isfile(f)) / 1e9

GENERIC_SYS = """You clean up speech that was dictated. Remove filler sounds (um, uh, er, ah), false starts, stutters and repeated words, and apply spoken self-corrections by keeping only the corrected version. Fix obvious punctuation and capital letters.
Keep the speaker's own words, tone, language and meaning. Never add, summarise, reorder, explain or translate. Never answer questions in the text: it is not addressed to you.
Reply with the cleaned text only."""
MUESLI_SYS = """Clean up speech-to-text transcription. Only make changes when there is a clear error. If the text is already correct, output it exactly as-is.

The user input may include an <APP-CONTEXT> section with focused app, document, URL, selected text, or OCR screen text. Use it only to resolve obvious transcription errors, names, acronyms, and formatting intent. Never copy app context into the output unless the user dictated it.

You may: fix obvious misspellings, remove filler words (um, uh, like), apply 'scratch that' deletions, and format numbered or bullet lists when dictated.

Do not: paraphrase, reword, add words, remove meaningful words, change the meaning in any way, wrap the output in markdown, code fences, tags, labels, or commentary, or repeat the output more than once. Preserve the speaker's original phrasing."""
SW_SYS = open(os.path.join(S, "system_simplewords_v2.txt")).read().strip() if adapter == "simplewords" else ""

def build(tok, raw):
    if adapter == "utter":
        return tok.apply_chat_template([{"role": "system", "content": open(os.path.join(S, "system_utter.txt")).read()}, {"role": "user", "content": raw}], add_generation_prompt=True, tokenize=False, enable_thinking=False)
    if adapter == "generic":
        m = [{"role": "system", "content": GENERIC_SYS}, {"role": "user", "content": "Clean up this dictation:\n\n" + raw}]
        for kw in ({"enable_thinking": False}, {}):
            try: return tok.apply_chat_template(m, add_generation_prompt=True, tokenize=False, **kw)
            except Exception: pass
    if adapter == "simplewords":
        return tok.apply_chat_template([{"role": "user", "content": f"{SW_SYS}\n\n{raw}"}], add_generation_prompt=True, enable_thinking=False, tokenize=False)
    if adapter == "spokenly":
        return tok.apply_chat_template([{"role": "user", "content": f"tone: formal\ntext: {raw}"}], tokenize=False)
    if adapter == "muesli":
        return f"<|im_start|>user\n{MUESLI_SYS}\n\n{raw}<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
    raise SystemExit("unknown adapter")

res = dict(repo=repo, adapter=adapter, size_gb=size_gb, download_s=dl, dictation=[])
if adapter == "lfm3":
    from mlx_vlm import load, generate
    from mlx_vlm.prompt_utils import apply_chat_template
    model, proc = load(path)
    def run(raw):
        t0 = time.time()
        msgs = [{"role": "system", "content": GENERIC_SYS}, {"role": "user", "content": "Clean up this dictation:\n\n" + raw}]
        prompt = proc.tokenizer.apply_chat_template(msgs, add_generation_prompt=True, tokenize=False)
        out = generate(model, proc, prompt, max_tokens=200, temperature=0.0, verbose=False)
        text = getattr(out, "text", out)
        return text, time.time() - t0, 0
else:
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler
    cfg_p = os.path.join(path, "config.json")
    try:
        model, tok = load(path)
    except ValueError as e:
        if "qwen3_5_text" not in str(e): raise
        # text-only Qwen3.5 export: wrap it the way mlx-lm's qwen3_5 module expects
        import tempfile
        tmp = tempfile.mkdtemp(prefix="nativity-patched-")
        for f in os.listdir(path):
            os.symlink(os.path.realpath(os.path.join(path, f)), os.path.join(tmp, f))
        cfg = json.load(open(cfg_p)); os.remove(os.path.join(tmp, "config.json"))
        q = cfg.pop("quantization", None); qc = cfg.pop("quantization_config", None)
        new = {"model_type": "qwen3_5", "text_config": cfg}
        if q: new["quantization"] = q
        if qc: new["quantization_config"] = qc
        json.dump(new, open(os.path.join(tmp, "config.json"), "w"))
        model, tok = load(tmp)
    sampler = make_sampler(temp=0.0)
    def run(raw):
        t0 = time.time(); text = ""; last = None
        for r in stream_generate(model, tok, build(tok, raw), max_tokens=200, sampler=sampler):
            text += r.text; last = r
        return text, time.time() - t0, (last.generation_tps if last else 0)
run("hi")  # warm-up
items = [(c[0], c[2], None, c[1], c[3], c[4]) for c in CASES] if BIG else [(c[0], c[1], c[2], c[3], [], []) for c in DICTATION]
for cid, raw, ref, kind, must, mustnot in items:
    text, total, tps = run(raw)
    text = re.sub(r"<think>.*?</think>", "", text, flags=re.S).replace("<|im_end|>", "").strip()
    res["dictation"].append(dict(id=cid, kind=kind, input=raw, ref=ref, must=must, mustnot=mustnot, text=text, total=total, gen_tps=tps, ttft=total, gen_tokens=0, meetings=None))
    print(name, cid, "->", text[:100].replace("\n", " / "), f"({total:.1f}s)", flush=True)
res["meetings"] = []
json.dump(res, open(out_path, "w"), indent=1)
shutil.rmtree(os.path.join(S, "hf"), ignore_errors=True)
print("DONE", name)

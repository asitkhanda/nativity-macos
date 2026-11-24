# Nativity for Mac: what we are integrating

Status: draft, 24 Nov 2026. Read with `dictation-only-spec.md` (behaviour) and `benchmarks/english-dictation/` (evidence).

## 1. The product in one line
Hold a key anywhere on the Mac, speak in any of the 22 official Indian languages or English, and clean text appears at the cursor. Everything runs on the Mac. Transcribe and Meetings stay in the app as Experimental switches, off by default.

## 2. What goes in, and where each part stands

"Tested" below means tested in this session on this Mac with recorded or synthetic input. Nothing has been tested with a real microphone, the real fn key, or real users.

| Part | What it is | Licence | Status |
|---|---|---|---|
| English speech | NVIDIA Parakeet TDT 0.6B v2, Q5_K_M GGUF, 539 MB, run by Handy's transcribe.cpp on the GPU | CC BY 4.0 model, MIT engine | Built. Tested end to end with a recorded clip: hands-free start, finish, correct text, about 75 ms per clip |
| Indian-language speech | Existing models: Shruti (Cactus), IndicConformer and SraVaani (ONNX Runtime) | Apache-2.0 / MIT | Already in the app. Not re-tested here. Earlier notes put read-speech error at about 10% (Hindi) to 39% (Odia, smallest model); spontaneous speech is untested |
| The pill | Black Liquid Glass capsule, blue orb, label, Voice Glow (`.pill`) in our own Dither Metal shader, ✕ in hands-free | MIT (Voice Glow), ours (shader) | Built. Checked with a live audio level and screenshots |
| Key handling | Hold = talk, quick single tap = discarded, double-tap = hands-free, fn or ✕ ends it, Esc cancels | ours | Built. Tested with synthetic Right Option events. Not tested with the real fn key |
| Text tidy | Spacing, capitals, "new line", personal dictionary, English filler words | ours | Built, unchanged |
| Polish | English only: Apple Intelligence, or the Qwen3.5 writer (about 3 GB) | Apple terms / Apache-2.0 | Exists. Found one problem, see 4 |
| Password safety | Refuses to type into password fields and when macOS secure input is on | ours | Built, not tested against real password boxes |
| Experimental extras | Transcribe screen, Meetings, call detection | ours | Switches built, off by default |

## 3. Candidates we measured but have not integrated

Same 132 clips, same harness, all on this Mac (details and caveats in `benchmarks/english-dictation/README.md`):

| Model | Size | Read speech (clean / other) | Dictation sentences | Speed | Verdict |
|---|---|---|---|---|---|
| Parakeet TDT 0.6B v2 | 539 MB | 1.9% / 1.9% | 0.6% | 60× realtime | **Keep as the English default.** Best here, writes numbers as digits ("$1,250") |
| Parakeet unified EN 0.6B | 541 MB | 2.1% / 2.1% | 0.8% | 57× | Close second. Worth a look if it adds streaming |
| Parakeet TDT 0.6B v3 | 549 MB | 2.5% / 2.6% | 0.6% | 54× | Slightly worse on English. Only useful for its European languages, which are not our target |
| Parakeet TDT-CTC 110M | 101 MB | 2.5% / 4.1% | 0.0% | 147× | **Candidate "Light" English** for 8 GB Macs. Does not write digits ("one thousand two hundred and fifty dollars") |
| Whisper large-v3 turbo | 620 MB | 2.8% / 4.2% | 1.7% | 3× | Slow here and turned "Priya" into "PREA". Not for English. May still matter for Indian languages |
| Nemotron streaming EN 0.6B | 539 MB | 3.4% / 3.3% | 1.9% | 58× | Candidate for live captions, where words appear as you speak |
| Moonshine base | 77 MB | 3.1% / 5.2% | 3.3% | 43× | Tiny, weaker. No reason to prefer it over the 110M Parakeet |
| Whisper small.en | 194 MB | 3.8% / 6.2% | 0.8% | 11× | Dominated by the 110M Parakeet |
| Granite 5.0 470M TurboCTC | 336 MB | 4.8% / 5.3% | 4.1% | 65× | Not competitive |

Caveats that matter: LibriSpeech is part of NVIDIA's training data, so Parakeet and Nemotron are flattered against Whisper; the dictation set is synthetic speech from Mac voices; nobody dictated, mumbled or had an Indian accent. **Do not quote these numbers outside the team.**

## 4. Problems found while testing (not yet fixed)

1. **Polish trims words you said. Fixed 24 Nov.** On a read clip the raw text was "The French, in return, invited the English…" and the typed text dropped ", in return,". The safety check only confirms no new words appear, not that none are lost. `PolishCheck` now accepts only removed fillers, stutters, restarts and taken-back corrections, and throws the polish away otherwise (12 cases tested, including this one). Polish is also skipped for dictations over 400 words. Not yet re-run through the real Apple or Qwen models on a batch of dictations.
2. **Every model is fetched in the background by default. Fixed 24 Nov.** `BackgroundModels` downloads all offline models (the 21 Quick models, Accurate, SraVaani, Shruti for each language) on every Mac. This Mac is 96% full. It now fetches English and the chosen language only; "Keep every language ready" in Settings brings back the old behaviour. Checked: a launch in Odia fetched only the Odia model. My earlier test launches started some of those downloads (about 1.3 GB now sits in `~/Library/Application Support/Offline`, including a partial `accurate.partial`).
3. **Close button needs the pointer already over the pill.** With the pointer far away, a jump-and-click on the ✕ was missed in my test, and the next click worked. A person's pointer usually travels there first, so this may not happen, but it needs checking by hand.
4. **Mirror lacks the English model.** The download falls back to Hugging Face. Publish it to `nativity-models.asit.space/<sha256>` before release.
5. **Pill label follows the setting, not the test key.** Cosmetic, debug only.

## 5. What is still to decide

| Decision | Recommendation |
|---|---|
| English default | Parakeet v2 Q5_K_M, as built |
| Light English for small Macs | Add Parakeet TDT-CTC 110M (101 MB) after real-dictation tests |
| Live text while speaking | Keep off by default. If wanted, trial Nemotron streaming EN |
| Silence filter (Silero VAD) | **Not for English.** Parakeet writes nothing on silence or noise, and trimming only helps recordings with long pauses (66 s clip: 1.1 s down to 0.12 s). **Add it to the Indian-language live path.** Tested on real Hindi, Odia and Telugu audio: the shipped live path wrote made-up text for a ringing tone, thumps and clatter, and Silero found no speech in any of them, at a cost of about 1.4 points of character error rate on whole clips. See `benchmarks/english-dictation/silence-filter.md` |
| Auto-detect language | Spike with VoxLingua107 (107 languages, in transcribe.cpp). Do not promise until tested on Indian languages |
| Indian-language polish | Apple's model has no Indic language. Needs a different model per language. Measure first, ship per language |
| Whisper or Qwen3-ASR for Indian languages | Spike only. Needs Indian-language test audio with reference text; the sets I tried (FLEURS) were not reachable. Do not replace IndicConformer or SraVaani without it |
| Fourth runtime | We now ship ONNX Runtime, Cactus, MLX and transcribe.cpp. Keep it, but revisit after the Indian-language spike: if transcribe.cpp could run those models too, one runtime could replace two |

## 6. Order of work

1. **Silero check on the Indian-language live path: built for Quick, Accurate and SraVaani; junk on a ring tone, thumps and clatter is gone.** Still to do: Shruti (Cactus), then test quiet speakers, trailing words and a real microphone.
1. **Fix before anyone else uses it:** ~~background fetch (4.2)~~ and ~~polish drops words (4.1)~~ are fixed; still to do: publish the English model to the mirror (4.4).
2. **Hand-test on the real Mac:** real microphone, real fn key on the built-in keyboard, a browser password box, Notes, Slack, a terminal, a full-screen app, a Bluetooth headset. Check the ✕ by hand.
3. **Real-dictation English test:** record 30 to 50 real dictations (including the two of you, Indian-accented English, background noise, disfluencies, names and numbers). Re-score Parakeet v2, unified EN, the 110M model and, only if useful, Whisper. This decides the Light tier.
4. **Onboarding and language list for the Mac:** English first, three permissions only, model download progress, per-language "Ready / Get".
5. **Indian-language spike:** build a small test set (Hindi, Bengali, Tamil, Odia at least; read and spontaneous) and compare the shipped models with Whisper large-v3 and Qwen3-ASR through transcribe.cpp. Use the earlier Indic notes for the baseline.
6. **Polish for non-English** and **auto-detect**, each per language, only after step 5.
7. **Release:** DMG and Homebrew cask through the existing workflow. Check notarization with the transcribe.cpp binary framework included.

## 7. Risks
- **Size and disk.** The app plus English is about 700 MB before any Indian-language model.
- **Memory.** English model (mmap, about 0.5 GB) plus the Qwen writer (about 3 GB) can be loaded together. Measure on an 8 GB Mac.
- **Attribution.** Parakeet is CC BY 4.0. The credit is on the Licenses screen and must stay.
- **Binary dependency.** The transcribe.cpp native library is a prebuilt framework pinned by SHA-256. If it is updated, re-pin and re-test; it is 0.x software and its API changes between minor versions.
- **Hardware key.** fn works only from Apple keyboards (Handy documents the same limit). Offer Right Option as the first alternative in onboarding.
- **Evidence.** Everything in section 3 is one machine, small samples, and mostly clean speech.

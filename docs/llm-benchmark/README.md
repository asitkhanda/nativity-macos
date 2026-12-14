# Clean-up model benchmark

Python harness and results used to pick the model that tidies English dictation (the Qwen3.5-0.8B fine-tune the app runs through MLX) and to judge other candidates. It is not part of the app build.

| File | What it is |
|---|---|
| `dataset.py`, `dataset2.py` | The test sentences: spoken dictation with the clean text each should become (`DICTATION`; `DSET=big` selects the larger set). |
| `run.py`, `run_dictation.py` | Run a Hugging Face model over the set (`python run_dictation.py <repo> <adapter>`; adapters match each specialist model's own prompt). Needs Apple Silicon and `mlx-lm`. |
| `score.py`, `score_big.py`, `score_dictation.py` | Score outputs: closeness to the expected text, dictionary terms, meeting-note facts and actions, and whether the model added words that were not said (`faithful`, the same rule as `PolishCheck`). |
| `results*`, `raw-outputs/` | What each model produced and its scores. |
| `candidates-2026-12-09.md` | Notes on writer-model candidates and pack sizes. |

The app's own safety check for model output is `Sources/Mac/PolishCheck.swift`; the benchmark's `faithful` score mirrors it.

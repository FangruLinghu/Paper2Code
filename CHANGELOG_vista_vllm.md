# Changelog: Adapt Paper2Code for vLLM via Apptainer on Vista

**Date**: 2026-03-24

## Summary
Added support for running PaperCoder on Vista using vLLM served via Apptainer.
No changes to the core Python pipeline — reuses the existing OpenAI-compatible scripts
(`1_planning.py`, `2_analyzing.py`, `3_coding.py`) by pointing the OpenAI client
at a local vLLM server.

## Files Changed

### 1. `Paper2Code/scripts/run_vllm_vista.sh` (NEW)
- Shell script that starts vLLM inside Apptainer, waits for health check,
  sets `OPENAI_API_KEY=dummy` and `OPENAI_BASE_URL=http://localhost:8000/v1`,
  then runs the existing OpenAI-based pipeline scripts.
- Shuts down vLLM server on completion.
- Modeled after `ptc_agent/run.sh`.

### 2. `Paper2Code/scripts/run_vllm_vista.slurm` (NEW)
- SLURM wrapper for submitting `run_vllm_vista.sh` on Vista (`gh-dev` partition).

### 3. `Paper2Code/codes/utils.py` (MODIFIED)
- `cal_cost()` (line ~240): made resilient to non-OpenAI models:
  - `model_cost.get(model_name, ...)` instead of `model_cost[model_name]` — avoids KeyError for vLLM-served models like `Qwen/Qwen3-32B`.
  - `response_json["usage"].get("prompt_tokens_details") or {}` — handles vLLM responses that may not include `prompt_tokens_details`.
  - `(cost_info['cached_input'] or 0.0)` — handles `None` values in cost table.

## No Changes Needed
- `1_planning.py`, `2_analyzing.py`, `3_coding.py` — already use `OpenAI` client which is vLLM-compatible via `OPENAI_BASE_URL`.
- `run_llm.sh` / `*_llm.py` — left untouched (direct vLLM Python API path, not used on Vista).

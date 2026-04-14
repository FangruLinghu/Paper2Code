#!/bin/bash
# run_vllm_vista.sh — Run PaperCoder on Vista using vLLM via Apptainer
# Loops over all papers in data/input/output_grobid/

# ---- Modules & Environment ----
module load gcc/13.2.0
module load cuda/12.6
module load python3/3.11.8
module load tacc-apptainer
source /work/09979/esther_lh/vista/python_venvs/ptc/bin/activate

# ---- Configuration ----
MODEL="Qwen/Qwen3-32B"
VLLM_PORT=8000
VLLM_SIF="/scratch/09979/esther_lh/code_gen/images/vllm_gh200_v085.sif"
INPUT_DIR="../data/input/output_grobid"

# ---- Start vLLM Server in Apptainer ----
echo "Starting vLLM server ($MODEL) ..."
apptainer exec --nv \
  --bind $HF_HOME:/root/.cache/huggingface \
  $VLLM_SIF \
  python -m vllm.entrypoints.openai.api_server \
    --model $MODEL \
    --dtype bfloat16 \
    --max-model-len 40960 \
    --gpu-memory-utilization 0.90 \
    --host 0.0.0.0 \
    --port $VLLM_PORT \
    --served-model-name $MODEL &

VLLM_PID=$!

echo "Waiting for vLLM to start..."
until curl -s http://localhost:${VLLM_PORT}/health > /dev/null 2>&1; do
    sleep 60
    echo "Still waiting..."
done
echo "vLLM is ready!"

# ---- Point OpenAI client at local vLLM ----
export OPENAI_API_KEY="dummy"
export OPENAI_BASE_URL="http://localhost:${VLLM_PORT}/v1"

# ---- Loop over all papers (skip cleaned files) ----
for PDF_JSON_PATH in ${INPUT_DIR}/*.json; do
    [[ "$(basename "$PDF_JSON_PATH")" == *_cleaned* ]] && continue
    PAPER_NAME=$(basename "$PDF_JSON_PATH" .json)
    OUTPUT_DIR="../data/output/${PAPER_NAME}_vllm"
    OUTPUT_REPO_DIR="../data/output/${PAPER_NAME}_vllm_repo"
    PDF_JSON_CLEANED_PATH="${OUTPUT_DIR}/${PAPER_NAME}_cleaned.json"

    echo "========================================"
    echo "Processing: $PAPER_NAME"
    echo "========================================"

    mkdir -p "$OUTPUT_DIR"
    mkdir -p "$OUTPUT_REPO_DIR"

    # Skip if already completed
    if [ -f "$OUTPUT_DIR/planning_response.json" ] && [ -d "$OUTPUT_REPO_DIR" ] && [ "$(ls -A "$OUTPUT_REPO_DIR" 2>/dev/null)" ]; then
        echo "Skipping $PAPER_NAME (already completed)"
        continue
    fi

    # ---- Preprocess ----
    echo "------- Preprocess -------"
    python ../codes/0_pdf_process.py \
        --input_json_path "$PDF_JSON_PATH" \
        --output_json_path "$PDF_JSON_CLEANED_PATH"

    # ---- PaperCoder Pipeline ----
    echo "------- PaperCoder -------"

    python ../codes/1_planning.py \
        --paper_name "$PAPER_NAME" \
        --gpt_version ${MODEL} \
        --pdf_json_path "$PDF_JSON_CLEANED_PATH" \
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at planning"; continue; }

    python ../codes/1.1_extract_config.py \
        --paper_name "$PAPER_NAME" \
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at extract_config"; continue; }

    cp -rp "${OUTPUT_DIR}/planning_config.yaml" "${OUTPUT_REPO_DIR}/config.yaml"

    python ../codes/2_analyzing.py \
        --paper_name "$PAPER_NAME" \
        --gpt_version ${MODEL} \
        --pdf_json_path "$PDF_JSON_CLEANED_PATH" \
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at analyzing"; continue; }

    python ../codes/3_coding.py \
        --paper_name "$PAPER_NAME" \
        --gpt_version ${MODEL} \
        --pdf_json_path "$PDF_JSON_CLEANED_PATH" \
        --output_dir "$OUTPUT_DIR" \
        --output_repo_dir "$OUTPUT_REPO_DIR" || { echo "FAILED: $PAPER_NAME at coding"; continue; }

    echo "Done: $PAPER_NAME"
done

# ---- Shutdown vLLM ----
echo "Shutting down vLLM..."
pkill -f "vllm.entrypoints.openai.api_server"
wait $VLLM_PID 2>/dev/null
echo "vLLM shut down. All papers processed!"

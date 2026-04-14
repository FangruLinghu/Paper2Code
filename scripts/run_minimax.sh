#!/bin/bash
# run_minimax.sh — Run PaperCoder using MiniMax API (OpenAI-compatible)
# Loops over all papers in data/input/output_grobid/
# Usage: bash run_minimax.sh                     # default single paper (see DEFAULT_PAPER)
#        bash run_minimax.sh --paper robust-clip  # override single paper
#        bash run_minimax.sh --all                # all papers in INPUT_DIR

# ---- Configuration ----
MODEL="MiniMax-M2.5"
INPUT_DIR="../data/input/output_grobid"
DEFAULT_PAPER="robust-clip"   # used when no --paper flag is passed

# ---- Parse flags ----
SINGLE_PAPER="$DEFAULT_PAPER"
ALL_PAPERS=0
while [[ $# -gt 0 ]]; do
    case $1 in
        --paper)
            SINGLE_PAPER="$2"
            shift 2
            ;;
        --all)
            ALL_PAPERS=1
            shift
            ;;
        --model)
            MODEL="$2"
            shift 2
            ;;
        *)
            shift
            ;;
    esac
done

# ---- Point OpenAI client at MiniMax ----
export OPENAI_API_KEY="${MINIMAX_API_KEY}"
export OPENAI_BASE_URL="https://api.minimax.io/v1"

if [ -z "$OPENAI_API_KEY" ]; then
    echo "Error: MINIMAX_API_KEY not set"
    exit 1
fi

# ---- Build paper list ----
if [ "$ALL_PAPERS" -eq 1 ]; then
    PAPER_LIST=(${INPUT_DIR}/*.json)
else
    PAPER_LIST=("${INPUT_DIR}/${SINGLE_PAPER}.json")
    if [ ! -f "${PAPER_LIST[0]}" ]; then
        echo "Error: ${PAPER_LIST[0]} not found"
        exit 1
    fi
fi

FAILED=()
SUCCEEDED=()

# ---- Loop over papers (skip cleaned files) ----
for PDF_JSON_PATH in "${PAPER_LIST[@]}"; do
    [[ "$(basename "$PDF_JSON_PATH")" == *_cleaned* ]] && continue
    PAPER_NAME=$(basename "$PDF_JSON_PATH" .json)
    OUTPUT_DIR="../data/output/${PAPER_NAME}_minimax"
    OUTPUT_REPO_DIR="../data/output/${PAPER_NAME}_minimax_repo"
    PDF_JSON_CLEANED_PATH="${OUTPUT_DIR}/${PAPER_NAME}_cleaned.json"

    echo "========================================"
    echo "Processing: $PAPER_NAME"
    echo "========================================"

    mkdir -p "$OUTPUT_DIR"
    mkdir -p "$OUTPUT_REPO_DIR"

    # Skip if already completed
    if [ -d "$OUTPUT_DIR/coding_artifacts" ] && [ "$(ls "$OUTPUT_DIR/coding_artifacts/"*_coding.txt 2>/dev/null | wc -l)" -gt 0 ]; then
        echo "Skipping $PAPER_NAME (already completed)"
        SUCCEEDED+=("$PAPER_NAME (skipped)")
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
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at planning"; FAILED+=("$PAPER_NAME"); continue; }

    python ../codes/1.1_extract_config.py \
        --paper_name "$PAPER_NAME" \
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at extract_config"; FAILED+=("$PAPER_NAME"); continue; }

    cp -rp "${OUTPUT_DIR}/planning_config.yaml" "${OUTPUT_REPO_DIR}/config.yaml"

    python ../codes/2_analyzing.py \
        --paper_name "$PAPER_NAME" \
        --gpt_version ${MODEL} \
        --pdf_json_path "$PDF_JSON_CLEANED_PATH" \
        --output_dir "$OUTPUT_DIR" || { echo "FAILED: $PAPER_NAME at analyzing"; FAILED+=("$PAPER_NAME"); continue; }

    python ../codes/3_coding.py \
        --paper_name "$PAPER_NAME" \
        --gpt_version ${MODEL} \
        --pdf_json_path "$PDF_JSON_CLEANED_PATH" \
        --output_dir "$OUTPUT_DIR" \
        --output_repo_dir "$OUTPUT_REPO_DIR" || { echo "FAILED: $PAPER_NAME at coding"; FAILED+=("$PAPER_NAME"); continue; }

    echo "Done: $PAPER_NAME"
    SUCCEEDED+=("$PAPER_NAME")
done

# ---- Summary ----
echo "========================================"
echo "SUMMARY"
echo "========================================"
echo "Succeeded (${#SUCCEEDED[@]}): ${SUCCEEDED[*]}"
echo "Failed    (${#FAILED[@]}):    ${FAILED[*]}"

[ ${#FAILED[@]} -eq 0 ] || exit 1

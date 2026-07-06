#!/bin/bash
set -euo pipefail

OUTPUT_ROOT="${OEL_OUTPUT_ROOT:-/home/ubuntu/jihun/experiments/oel}"
MODEL_PATH=""
OUTPUT_DIR=""
EXP_NAME=""
CKPT=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) MODEL_PATH="$2"; shift 2 ;;
        --exp_name) EXP_NAME="$2"; shift 2 ;;
        --ckpt) CKPT="$2"; shift 2 ;;
        --output_dir) OUTPUT_DIR="$2"; shift 2 ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done

if [[ -n "$EXP_NAME" && -n "$CKPT" ]]; then
    actor_dir="${OUTPUT_ROOT}/${EXP_NAME}/global_step_${CKPT}/actor"
    MODEL_PATH="${actor_dir}/huggingface"
    mkdir -p "$MODEL_PATH"
    find "$actor_dir" -maxdepth 1 -type f ! -name '*.pt' -exec cp {} "$MODEL_PATH/" \;
    python tools/merge_model2hf.py --local_dir "$actor_dir"
fi
if [[ -z "$MODEL_PATH" || -z "$OUTPUT_DIR" ]]; then
    echo "Supply --output_dir and either --model or --exp_name/--ckpt" >&2
    exit 2
fi
if ! command -v lm_eval >/dev/null; then
    echo "lm_eval is not installed; install lm-evaluation-harness first" >&2
    exit 127
fi

mkdir -p "$OUTPUT_DIR"
HF_ALLOW_CODE_EVAL=1 lm_eval --model vllm \
    --model_args "pretrained=${MODEL_PATH},enable_thinking=False" \
    --tasks ifeval --batch_size auto \
    --gen_kwargs temperature=0.7,top_p=0.8,top_k=20,min_p=0,do_sample=True \
    --apply_chat_template --fewshot_as_multiturn --write_out --show_config \
    --seed 42 --output_path "$OUTPUT_DIR" --confirm_run_unsafe_code

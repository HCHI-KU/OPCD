#!/bin/bash
set -euo pipefail

OUTPUT_ROOT="${OEL_OUTPUT_ROOT:-/home/ubuntu/jihun/experiments/oel}"
MODEL_PATH=""
EXP_NAME=""
CKPT=""
OUTPUT_DIR=""
EXPERIENCE_PATH=""
EXPERIENCE_MAX_LENGTH=8192
MAX_RESPONSE_LENGTH=1024
TEXTGAME_NAME="Sokoban-v0"
TEXTGAME_MAX_STEPS=5
TEXTGAME_NO_THINK=True
HELD_OUT_SIZE=128
HELD_OUT_ROLLOUT=10
SEED=42
NNODES=1
RUN_NAME=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --model) MODEL_PATH="$2"; shift 2 ;;
        --exp_name) EXP_NAME="$2"; shift 2 ;;
        --ckpt) CKPT="$2"; shift 2 ;;
        --output_dir) OUTPUT_DIR="$2"; shift 2 ;;
        --experience_path) EXPERIENCE_PATH="$2"; shift 2 ;;
        --experience_max_length) EXPERIENCE_MAX_LENGTH="$2"; shift 2 ;;
        --max_response_length) MAX_RESPONSE_LENGTH="$2"; shift 2 ;;
        --textgame_name) TEXTGAME_NAME="$2"; shift 2 ;;
        --textgame_max_steps) TEXTGAME_MAX_STEPS="$2"; shift 2 ;;
        --textgame_no_think) TEXTGAME_NO_THINK="$2"; shift 2 ;;
        --held_out_size) HELD_OUT_SIZE="$2"; shift 2 ;;
        --held_out_rollout) HELD_OUT_ROLLOUT="$2"; shift 2 ;;
        --seed) SEED="$2"; shift 2 ;;
        --nnodes) NNODES="$2"; shift 2 ;;
        --run_name) RUN_NAME="$2"; shift 2 ;;
        --) shift; break ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done

if [[ -z "$OUTPUT_DIR" ]]; then
    echo "--output_dir is required" >&2
    exit 2
fi
if [[ -n "$EXP_NAME" || -n "$CKPT" ]]; then
    if [[ -z "$EXP_NAME" || -z "$CKPT" ]]; then
        echo "--exp_name and --ckpt must be supplied together" >&2
        exit 2
    fi
    actor_dir="${OUTPUT_ROOT}/${EXP_NAME}/global_step_${CKPT}/actor"
    MODEL_PATH="${actor_dir}/huggingface"
    mkdir -p "$MODEL_PATH"
    find "$actor_dir" -maxdepth 1 -type f ! -name '*.pt' -exec cp {} "$MODEL_PATH/" \;
    python tools/merge_model2hf.py --local_dir "$actor_dir"
fi
if [[ -z "$MODEL_PATH" ]]; then
    echo "Supply either --model or --exp_name/--ckpt" >&2
    exit 2
fi

mkdir -p "$OUTPUT_DIR"
RUN_NAME="${RUN_NAME:-$(basename "$OUTPUT_DIR")-eval}"
MAX_PROMPT_LENGTH=$((EXPERIENCE_MAX_LENGTH + 512 * TEXTGAME_MAX_STEPS))
PPO_MAX_TOKEN_LEN_PER_GPU=$((MAX_PROMPT_LENGTH + MAX_RESPONSE_LENGTH + 4096))

PREPEND=False
MULTI=False
if [[ -n "$EXPERIENCE_PATH" ]]; then
    PREPEND=True
    MULTI=True
fi

export NCCL_TIMEOUT=36000
export TOKENIZERS_PARALLELISM=true
export HYDRA_FULL_ERROR=1

python3 -m verl.trainer.main_ppo \
    data.prompt_key=content \
    data.val_batch_size=1 \
    data.max_prompt_length="$MAX_PROMPT_LENGTH" \
    data.max_response_length="$MAX_RESPONSE_LENGTH" \
    data.truncation=right \
    actor_rollout_ref.model.path="$MODEL_PATH" \
    actor_rollout_ref.model.use_remove_padding=True \
    actor_rollout_ref.actor.use_dynamic_bsz=True \
    actor_rollout_ref.actor.ppo_max_token_len_per_gpu="$PPO_MAX_TOKEN_LEN_PER_GPU" \
    actor_rollout_ref.rollout.max_num_batched_tokens="$PPO_MAX_TOKEN_LEN_PER_GPU" \
    actor_rollout_ref.actor.ulysses_sequence_parallel_size=1 \
    actor_rollout_ref.actor.fsdp_config.param_offload=True \
    actor_rollout_ref.actor.fsdp_config.optimizer_offload=True \
    actor_rollout_ref.rollout.tensor_model_parallel_size=1 \
    actor_rollout_ref.rollout.name=vllm \
    actor_rollout_ref.rollout.temperature=0.7 \
    actor_rollout_ref.rollout.gpu_memory_utilization=0.8 \
    actor_rollout_ref.rollout.n=1 \
    actor_rollout_ref.ref.fsdp_config.param_offload=True \
    actor_rollout_ref.rollout.val_kwargs.do_sample=True \
    actor_rollout_ref.rollout.val_kwargs.temperature=0.7 \
    actor_rollout_ref.rollout.val_kwargs.top_p=0.8 \
    actor_rollout_ref.rollout.val_kwargs.top_k=20 \
    trainer.stage=extract \
    trainer.eval_wo_experience=True \
    trainer.eval_prepend_experience="$PREPEND" \
    trainer.eval_multi_experience="$MULTI" \
    trainer.experience_path="${EXPERIENCE_PATH:-null}" \
    trainer.experience_max_length="$EXPERIENCE_MAX_LENGTH" \
    trainer.setting=textgame \
    trainer.textgame_env_id="$TEXTGAME_NAME" \
    trainer.textgame_max_steps="$TEXTGAME_MAX_STEPS" \
    trainer.textgame_wfeedback=True \
    trainer.textgame_keep_reasoning=True \
    trainer.textgame_max_prompt_length="$MAX_PROMPT_LENGTH" \
    trainer.textgame_max_response_length="$MAX_RESPONSE_LENGTH" \
    trainer.textgame_no_think="$TEXTGAME_NO_THINK" \
    trainer.textgame_total_steps=20000 \
    trainer.val_before_train=True \
    trainer.val_only=True \
    trainer.val_samples_limit=0 \
    trainer.held_out_size="$HELD_OUT_SIZE" \
    trainer.held_out_rollout="$HELD_OUT_ROLLOUT" \
    trainer.logger="['console','wandb']" \
    trainer.project_name="${WANDB_PROJECT:-oel-experience-ablation}" \
    trainer.experiment_name="$RUN_NAME" \
    trainer.n_gpus_per_node="${GPUS_PER_NODE:-4}" \
    trainer.nnodes="$NNODES" \
    trainer.validation_data_dir="$OUTPUT_DIR" \
    trainer.default_local_dir="$OUTPUT_DIR/runtime" \
    actor_rollout_ref.rollout.enforce_eager=True \
    actor_rollout_ref.rollout.free_cache_engine=True \
    actor_rollout_ref.rollout.enable_sleep_hack=True \
    +actor_rollout_ref.rollout.seed="$SEED" \
    "$@"

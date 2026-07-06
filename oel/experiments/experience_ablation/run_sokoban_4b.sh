#!/bin/bash
set -euo pipefail

# Compare where the same Sokoban experience lives:
#   context_only: frozen base weights + experience prompt
#   weight_only:  consolidated weights + empty experience prompt
#   oel_hybrid:   consolidated weights + experience prompt

STAGE="${1:-all}"
export OEL_OUTPUT_ROOT="${OEL_OUTPUT_ROOT:-/home/ubuntu/jihun/experiments/oel}"
export GPUS_PER_NODE="${GPUS_PER_NODE:-4}"
export WANDB_PROJECT="${WANDB_PROJECT:-oel-experience-ablation}"
# Avoid accidentally attaching to a stale/shared Ray head with a different GPU
# resource count. Each stage owns a local Ray runtime.
export RAY_ADDRESS="${RAY_ADDRESS:-local}"

MODEL="${MODEL:-Qwen/Qwen3-4B-Instruct-2507}"
PREFIX="${PREFIX:-ablation-sokoban-q3-4b-r1}"
export WANDB_RUN_GROUP="$PREFIX"
export WANDB_TAGS="${WANDB_TAGS:-oel,sokoban,experience-placement,qwen3-4b}"
EXTRACT_NAME="${PREFIX}-extract"
DEPLOY_NAME="${PREFIX}-deploy"
TRAIN_NAME="${PREFIX}-weight"
EVAL_ROOT="${OEL_OUTPUT_ROOT}/${PREFIX}-eval"
EXPERIENCE_LIST="${OEL_OUTPUT_ROOT}/${EXTRACT_NAME}/experience_list.txt"

# paper: 50..500/50 (K=10); smoke: one seed with three pipeline steps
PROFILE="${PROFILE:-paper}"
if [[ "$PROFILE" == "smoke" ]]; then
    EXTRACT_START=1
    EXTRACT_END=1
    EXTRACT_STEP=1
    ACCUMULATION_STEPS=3
    EXPERIENCE_STEP=3
    TRAIN_STEPS=3
    HELD_OUT_SIZE=8
    HELD_OUT_ROLLOUT=2
else
    EXTRACT_START=50
    EXTRACT_END=500
    EXTRACT_STEP=50
    ACCUMULATION_STEPS=100
    EXPERIENCE_STEP=50
    TRAIN_STEPS=100
    HELD_OUT_SIZE=128
    HELD_OUT_ROLLOUT=10
fi
export OEL_HELD_OUT_SIZE="$HELD_OUT_SIZE"
export OEL_HELD_OUT_ROLLOUT=1

extract() {
    export WANDB_JOB_TYPE=extraction
    # H100 NVL has ample VRAM, while this node has only ~126 GiB host RAM.
    # Keep FSDP shards on GPU and reserve headroom by shrinking vLLM's KV cache.
    export OEL_EXTRACT_PARAM_OFFLOAD="${OEL_EXTRACT_PARAM_OFFLOAD:-False}"
    export OEL_EXTRACT_OPTIMIZER_OFFLOAD="${OEL_EXTRACT_OPTIMIZER_OFFLOAD:-False}"
    export OEL_EXTRACT_REF_PARAM_OFFLOAD="${OEL_EXTRACT_REF_PARAM_OFFLOAD:-False}"
    export OEL_EXTRACT_GPU_MEMORY_UTILIZATION="${OEL_EXTRACT_GPU_MEMORY_UTILIZATION:-0.55}"
    bash scripts/textgame_extract_inturn.sh \
        "${EXTRACT_NAME},${EXTRACT_START},${EXTRACT_END},${EXTRACT_STEP},${MODEL},,v4,${ACCUMULATION_STEPS},True,8192,Sokoban-v0,1024,5,True,1,"
    python tools/make_exp_list.py \
        "${EXTRACT_NAME},${EXTRACT_START},${EXTRACT_END},${EXTRACT_STEP},${ACCUMULATION_STEPS},${EXPERIENCE_STEP}"
}

train() {
    export WANDB_JOB_TYPE=deploy-collection
    bash scripts/textgame_generate_deploy.sh \
        --model "$MODEL" --exp_name "$DEPLOY_NAME" --nnodes 1 --oel_round 1 \
        --experience_max_length 8192 --textgame_name Sokoban-v0 \
        --max_response_length 1024 --textgame_max_steps 5 \
        --textgame_no_think True --total_training_steps "$TRAIN_STEPS"
    export WANDB_JOB_TYPE=consolidation
    bash scripts/textgame_consolidate.sh \
        --model "$MODEL" --exp_name "$TRAIN_NAME" --nnodes 1 --oel_round 1 \
        --kl_loss_type full --kl_topk 256 --actor_lr 1e-6 \
        --experience_max_length 8192 --textgame_name Sokoban-v0 \
        --max_response_length 1024 --textgame_max_steps 5 \
        --textgame_no_think True \
        --deploy_save_dir "${OEL_OUTPUT_ROOT}/${DEPLOY_NAME}/deploy_data" \
        --exp_path "$EXPERIENCE_LIST" --total_training_steps "$TRAIN_STEPS" \
        --save_freq "$TRAIN_STEPS" \
        actor_rollout_ref.actor.fsdp_config.param_offload=False \
        actor_rollout_ref.actor.fsdp_config.optimizer_offload=False \
        actor_rollout_ref.ref.fsdp_config.param_offload=False \
        actor_rollout_ref.rollout.gpu_memory_utilization=0.55
}

eval_one() {
    local condition="$1" task="$2" model_kind="$3" use_context="$4"
    local env no_think
    if [[ "$task" == "sokoban" ]]; then
        env="Sokoban-v0"
        no_think=True
    else
        env="FrozenLake-v0-raw"
        # Keep generation mode fixed to the trained non-thinking policy. This
        # makes cross-task deltas attributable to memory placement.
        no_think=True
    fi

    local model_args=(--model "$MODEL")
    if [[ "$model_kind" == "trained" ]]; then
        model_args=(--exp_name "$TRAIN_NAME" --ckpt "$TRAIN_STEPS")
    fi
    local context_args=()
    if [[ "$use_context" == "yes" ]]; then
        context_args=(--experience_path "$EXPERIENCE_LIST")
    fi

    bash scripts/textgame_eval_ablation.sh \
        "${model_args[@]}" "${context_args[@]}" \
        --output_dir "${EVAL_ROOT}/${condition}/${task}" \
        --run_name "${PREFIX}-${condition}-${task}-eval" \
        --experience_max_length 8192 --textgame_name "$env" \
        --max_response_length 1024 --textgame_max_steps 5 \
        --textgame_no_think "$no_think" --held_out_size "$HELD_OUT_SIZE" \
        --held_out_rollout "$HELD_OUT_ROLLOUT" --seed 42
}

evaluate() {
    export WANDB_JOB_TYPE=evaluation
    for task in sokoban frozenlake; do
        eval_one baseline "$task" base no
        eval_one context_only "$task" base yes
        eval_one weight_only "$task" trained no
        eval_one oel_hybrid "$task" trained yes
    done
    python experiments/experience_ablation/summarize.py \
        --eval-root "$EVAL_ROOT" \
        --output "${EVAL_ROOT}/summary.json" \
        --wandb-project "$WANDB_PROJECT" \
        --wandb-run-name "${PREFIX}-summary"
}

case "$STAGE" in
    extract) extract ;;
    train) train ;;
    eval) evaluate ;;
    all) extract; train; evaluate ;;
    *) echo "Usage: $0 {extract|train|eval|all}" >&2; exit 2 ;;
esac

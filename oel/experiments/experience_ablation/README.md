# Experience placement ablation

This experiment holds extracted Sokoban knowledge fixed and changes only where
that knowledge is available:

| condition | model weights | inference context |
|---|---|---|
| `baseline` | base | empty |
| `context_only` | base | Sokoban experience |
| `weight_only` | consolidated | empty |
| `oel_hybrid` | consolidated | Sokoban experience |

`oel_hybrid` represents the operating point between OEL rounds: prior knowledge
has been consolidated and the current accumulated knowledge remains available in
context. `weight_only` is the paper's post-consolidation evaluation point.

Both Sokoban and Frozen Lake use the same held-out map seeds. The summary reports
target-task gain and cross-task forgetting, defined as
`FrozenLake(base) - FrozenLake(condition)`. Context conditions cycle through the
K independently extracted experience files, one per rollout; they are not
concatenated.

Run a two-experience, two-training-step integration test first:

```bash
cd /home/ubuntu/jihun/LMOps/oel
PROFILE=smoke bash experiments/experience_ablation/run_sokoban_4b.sh all
```

Run the paper-scale first-round experiment:

```bash
PROFILE=paper bash experiments/experience_ablation/run_sokoban_4b.sh all
```

Stages can be resumed independently with `extract`, `train`, and `eval`.

IF-Eval only needs the base and consolidated models: `context_only` has unchanged
weights, while `weight_only` and `oel_hybrid` share weights. Run it with
`run_ifeval.sh` after installing EleutherAI's lm-evaluation-harness.

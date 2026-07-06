#!/usr/bin/env python3
import argparse
import json
from pathlib import Path


def load_score(path: Path) -> float:
    values = json.loads(path.read_text())
    if not values:
        raise ValueError(f"No scores in {path}")
    return float(values[-1])


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--eval-root", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--wandb-project")
    parser.add_argument("--wandb-run-name", default="experience-ablation-summary")
    args = parser.parse_args()

    conditions = ("baseline", "context_only", "weight_only", "oel_hybrid")
    tasks = ("sokoban", "frozenlake")
    scores = {
        condition: {
            task: load_score(args.eval_root / condition / task / "scores.json")
            for task in tasks
        }
        for condition in conditions
    }
    baseline = scores["baseline"]
    rows = []
    for condition in conditions:
        rows.append(
            {
                "condition": condition,
                "sokoban_pass_rate": scores[condition]["sokoban"],
                "sokoban_gain": scores[condition]["sokoban"] - baseline["sokoban"],
                "frozenlake_pass_rate": scores[condition]["frozenlake"],
                "frozenlake_forgetting": baseline["frozenlake"] - scores[condition]["frozenlake"],
            }
        )

    result = {"metric_definition": "forgetting = baseline_other - condition_other", "rows": rows}
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))

    if args.wandb_project:
        import os
        import wandb

        run = wandb.init(
            project=args.wandb_project,
            name=args.wandb_run_name,
            group=os.environ.get("WANDB_RUN_GROUP") or None,
            job_type="summary",
            tags=["oel", "ablation", "summary"],
            config={"forgetting_definition": result["metric_definition"]},
        )
        table = wandb.Table(columns=list(rows[0]), data=[[row[key] for key in rows[0]] for row in rows])
        run.log({"ablation/results": table})
        for row in rows:
            condition = row["condition"]
            for key, value in row.items():
                if key != "condition":
                    run.summary[f"{condition}/{key}"] = value
        run.summary["run_status"] = "completed"
        run.finish()


if __name__ == "__main__":
    main()

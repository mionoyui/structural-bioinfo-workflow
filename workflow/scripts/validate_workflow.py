#!/usr/bin/env python3
"""Snakemakeワークフロー実行前バリデーションスクリプト。

手動で実行して、Dockerイメージ・キャッシュ・入力ファイルが
すべて揃っていることを確認する。

使い方:
    python workflow/scripts/validate_workflow.py
"""

import subprocess
import sys
import os
import yaml
from pathlib import Path

CONFIG_PATH = Path("config/config.yaml")


def load_config():
    with open(CONFIG_PATH) as f:
        return yaml.safe_load(f)


def check_docker_images(cfg):
    errors = []
    for tool, info in cfg["containers"].items():
        image = info["image"]
        r = subprocess.run(
            ["docker", "image", "inspect", image],
            capture_output=True,
        )
        if r.returncode != 0:
            errors.append(
                f"Docker image not found: {image}\n"
                f"  -> docker pull {image}"
            )
    return errors


def check_cache_dirs(cfg):
    errors = []
    for tool, path in cfg["resources"]["cache"].items():
        expanded = Path(os.path.expanduser(path))
        if not expanded.exists():
            errors.append(
                f"Cache directory missing for {tool}: {expanded}\n"
                f"  -> Run {tool} once to download model weights"
            )
    return errors


def check_input_files(_cfg):
    errors = []
    ext_map = {
        "boltz":       [".fasta"],
        "colabfold":   [".fasta"],
        "proteinmpnn": [".pdb"],
        "boltzgen":    [".cif", "_design.yaml"],
    }
    for tool, exts in ext_map.items():
        input_yaml = Path(f"input/{tool}/input.yaml")
        if not input_yaml.exists():
            continue
        tool_cfg = yaml.safe_load(input_yaml.read_text())
        for sample in tool_cfg.get("samples", []):
            for ext in exts:
                p = Path(f"input/{tool}/{sample}{ext}")
                if not p.exists():
                    errors.append(f"Missing input file: {p}")
    return errors


def main():
    if not CONFIG_PATH.exists():
        print(f"ERROR: Config file not found: {CONFIG_PATH}")
        sys.exit(1)

    cfg = load_config()
    all_errors = []

    print("Checking Docker images...")
    all_errors.extend(check_docker_images(cfg))

    print("Checking cache directories...")
    all_errors.extend(check_cache_dirs(cfg))

    print("Checking input files...")
    all_errors.extend(check_input_files(None))

    if all_errors:
        print("\nVALIDATION FAILED:")
        for e in all_errors:
            for line in e.splitlines():
                print(f"  {line}")
        sys.exit(1)
    else:
        print("\nAll validation checks passed.")


if __name__ == "__main__":
    main()

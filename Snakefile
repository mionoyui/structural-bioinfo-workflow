import yaml
from pathlib import Path
from datetime import datetime

configfile: "config/config.yaml"

RUN_ID = datetime.now().strftime("%Y%m%d_%H%M")


def _load_input_yaml(tool):
    """input/{tool}/input.yaml を読み込む。ファイルが存在しない場合は空の辞書を返す。"""
    p = Path(f"input/{tool}/input.yaml")
    return yaml.safe_load(p.read_text()) if p.exists() else {}


# 各ツールの input.yaml を読み込む
# params セクションは global config.yaml のデフォルト値を上書きする
_tool_cfgs = {}
for _tool in ("boltz", "colabfold", "proteinmpnn", "boltzgen"):
    _tool_cfgs[_tool] = _load_input_yaml(_tool)
    config["params"][_tool].update(_tool_cfgs[_tool].get("params", {}))

BOLTZ_SAMPLES       = _tool_cfgs["boltz"].get("samples", [])
COLABFOLD_SAMPLES   = _tool_cfgs["colabfold"].get("samples", [])
PROTEINMPNN_SAMPLES = _tool_cfgs["proteinmpnn"].get("samples", [])
BOLTZGEN_SAMPLES    = _tool_cfgs["boltzgen"].get("samples", [])

include: "workflow/rules/boltz.smk"
include: "workflow/rules/colabfold.smk"
include: "workflow/rules/proteinmpnn.smk"
include: "workflow/rules/boltzgen.smk"


# ── Named target rules ─────────────────────────────────────────────────────────
# ツール名 or サブコマンド名で直接指定して実行するためのエントリポイント。
# 例: snakemake boltz / snakemake proteinmpnn / snakemake boltzgen_stage
# ワイルドカードを持たないため、サンプルは input/{tool}/input.yaml から読み込む。

rule boltz:
    input:
        expand(
            f"results/boltz/{RUN_ID}/{{sample}}/boltz_results_{{sample}}/predictions/{{sample}}/{{sample}}_model_0.cif",
            sample=BOLTZ_SAMPLES,
        ),

rule colabfold:
    input:
        expand(
            f"results/colabfold/{RUN_ID}/{{sample}}/{{sample}}.done.txt",
            sample=COLABFOLD_SAMPLES,
        ),

rule proteinmpnn:
    input:
        expand(
            f"results/proteinmpnn/{RUN_ID}/{{sample}}/seqs/{{sample}}.fa",
            sample=PROTEINMPNN_SAMPLES,
        ),

rule boltzgen_stage:
    """BoltzGenの入力ステージングのみ実行（CIFコピー＋YAMLパス書き換え）。"""
    input:
        expand(
            f"results/boltzgen/{RUN_ID}/{{sample}}/input/{{sample}}.cif",
            sample=BOLTZGEN_SAMPLES,
        ),

rule boltzgen:
    """BoltzGenの全ステップ（stage → design）を実行。"""
    input:
        expand(
            f"results/boltzgen/{RUN_ID}/{{sample}}/work/final_ranked_designs/final_designs_metrics_{{budget}}.csv",
            sample=BOLTZGEN_SAMPLES,
            budget=config["params"]["boltzgen"]["budget"],
        ),

"""BoltzGen入力ステージングスクリプト。

Snakemakeの `script:` ディレクティブから呼び出される。
CIFファイルをステージングディレクトリにコピーし、
design YAML内のCIFファイルパスをコンテナ内部パス (/work/input/) に書き換える。

BoltzGenコンテナは内部でYAML内のパスを直接参照するため、
実行前にホストパスをコンテナマウントパスに変換する必要がある。
"""

import shutil
import yaml
from pathlib import Path

# Snakemakeが `snakemake` オブジェクトを自動でインジェクトする
src_cif = Path(snakemake.input.cif)  # noqa: F821
src_yaml = Path(snakemake.input.design_yaml)  # noqa: F821
src_config = Path(snakemake.input.config)  # noqa: F821
out_cif = Path(snakemake.output.staged_cif)  # noqa: F821
out_yaml = Path(snakemake.output.staged_yaml)  # noqa: F821
out_config = Path(snakemake.output.config_copy)  # noqa: F821
sample = snakemake.wildcards.sample  # noqa: F821
log_path = Path(snakemake.log[0])  # noqa: F821

log_path.parent.mkdir(parents=True, exist_ok=True)

with open(log_path, "w") as log:
    try:
        # CIFをステージングディレクトリにコピー
        out_cif.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src_cif, out_cif)
        log.write(f"Copied {src_cif} -> {out_cif}\n")

        # input.yaml を results にコピー（実行設定の保存）
        shutil.copy2(src_config, out_config)
        log.write(f"Copied {src_config} -> {out_config}\n")

        # design YAMLを読み込み、CIFパスをコンテナ内部パスに書き換え
        with open(src_yaml) as f:
            design = yaml.safe_load(f)

        def rewrite_paths(obj, sample):
            """CIFまたはPDBファイルへの参照をコンテナ内部パスに置換する。"""
            if isinstance(obj, dict):
                return {k: rewrite_paths(v, sample) for k, v in obj.items()}
            if isinstance(obj, list):
                return [rewrite_paths(v, sample) for v in obj]
            if isinstance(obj, str) and (
                obj.endswith(".cif") or obj.endswith(".pdb")
            ):
                container_path = f"/work/input/{sample}.cif"
                log.write(f"Rewrote path: {obj} -> {container_path}\n")
                return container_path
            return obj

        design = rewrite_paths(design, sample)

        with open(out_yaml, "w") as f:
            yaml.dump(design, f, default_flow_style=False, allow_unicode=True)
        log.write(f"Written staged YAML -> {out_yaml}\n")

    except Exception as e:
        log.write(f"ERROR: {e}\n")
        raise

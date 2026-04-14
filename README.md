# structural-bioinfo-workflow

構造バイオインフォマティクスツールの Snakemake ワークフロー。
[structural-bioinfo-containers](../structural-bioinfo-containers) の Docker コンテナを orchestrate する。

## ツール

| ツール | 入力 | 出力 | CUDA |
|--------|------|------|------|
| **Boltz** | FASTA | 構造 (CIF) + 信頼スコア (JSON) | 13 (ドライバ >= 575) |
| **ColabFold** | FASTA | 構造 (PDB) × num_models | 12 (ドライバ >= 525) |
| **ProteinMPNN** | 構造 (PDB) | 設計配列 (FASTA) | 12 (ドライバ >= 525) |
| **BoltzGen** | 構造 (CIF) + design YAML | バインダー設計 (CIF + metrics CSV) | 13 (ドライバ >= 575) |

## 必要条件

- Docker + nvidia-container-toolkit
- [pixi](https://pixi.sh) — 環境管理（Snakemake + PyYAML を管理）

```bash
# pixi のインストール
curl -fsSL https://pixi.sh/install.sh | bash

# 依存関係のセットアップ
pixi install
```

## ワークフロー設計

```
input/{tool}/
  input.yaml        ← サンプルリスト + パラメータ上書き（編集する唯一のファイル）
  {sample}.*        ← 入力ファイル（FASTA / PDB / CIF）

config/config.yaml  ← インフラ設定（コンテナイメージ・GPU・キャッシュパス）
                       通常は編集不要

results/{tool}/{run_id}/{sample}/...   ← 結果
logs/{tool}/{run_id}/{sample}/...      ← ログ
```

実行ごとに `YYYYMMDD_HHMM` の `run_id` が付与される。同じサンプルを異なるパラメータで複数回実行しても結果が混在しない。

## クイックスタート

### 1. 入力ファイルを配置

```bash
# Boltz / ColabFold: FASTA ファイルを配置
cp your_protein.fasta input/boltz/your_protein.fasta
cp your_protein.fasta input/colabfold/your_protein.fasta

# ProteinMPNN: PDB ファイルを配置
cp your_structure.pdb input/proteinmpnn/your_structure.pdb

# BoltzGen: CIF + design YAML を配置（YAML名は {sample}_design.yaml）
cp target.cif input/boltzgen/target.cif
cp design_spec.yaml input/boltzgen/target_design.yaml
```

### 2. input.yaml にサンプルを追加

```yaml
# input/boltz/input.yaml
samples:
  - your_protein    # input/boltz/your_protein.fasta が必要
```

```yaml
# input/boltzgen/input.yaml
samples:
  - target          # input/boltzgen/target.cif + target_design.yaml が必要
params:             # デフォルト値（config/config.yaml）を上書きしたい場合のみ
  num_designs: 5
  budget: 50
```

### 3. 実行

```bash
# ドライラン（実行計画の確認）
pixi run snakemake -n --cores 1 boltz

# 実行（ツール名をターゲットとして指定）
pixi run snakemake --cores 1 boltz
pixi run snakemake --cores 1 colabfold
pixi run snakemake --cores 1 proteinmpnn
pixi run snakemake --cores 1 boltzgen

# 複数ツールを同時に実行
pixi run snakemake --cores 1 boltz colabfold
```

## 入力フォーマット

### Boltz / ColabFold — FASTA

Boltz はヘッダーにチェーン・分子種の指定が必要:

```
>A|protein
MKTAYIAKQRQISFVK...
```

ColabFold は通常の FASTA 形式で OK:

```
>protein_name
MKTAYIAKQRQISFVK...
```

### BoltzGen — design YAML

```yaml
entities:
  - protein:
      id: B
      sequence: 8..16    # 設計する残基数の範囲
      cyclic: true       # 環状ペプチドの場合

  - file:
      path: /work/input/target.cif    # コンテナ内パス（prepare_boltzgen が自動書き換え）
      include:
        - chain:
            id: A
      binding_types:
        - chain:
            id: A
            binding: 12,14,61,63     # 結合させたい残基番号
```

## 出力先

```
results/
├── boltz/{run_id}/{sample}/boltz_results_{sample}/predictions/{sample}/
│   ├── {sample}_model_0.cif
│   └── confidence_{sample}_model_0.json
├── colabfold/{run_id}/{sample}/
│   ├── {sample}_unrelaxed_rank_001_*.pdb
│   └── {sample}.done.txt
├── proteinmpnn/{run_id}/{sample}/seqs/
│   └── {sample}.fa
└── boltzgen/{run_id}/{sample}/work/final_ranked_designs/
    ├── final_designs_metrics_{budget}.csv
    └── final_{budget}_designs/

logs/
├── boltz/{run_id}/{sample}/boltz.log
├── colabfold/{run_id}/{sample}/colabfold.log
├── proteinmpnn/{run_id}/{sample}/proteinmpnn.log
└── boltzgen/{run_id}/{sample}/boltzgen_budget{budget}.log
```

各ツールの `input.yaml` が `results/{tool}/{run_id}/{sample}/input.yaml` にコピーされるため、どのパラメータで得た結果かを後から確認できる。

## 実行前バリデーション

Docker イメージ・キャッシュディレクトリ・入力ファイルの存在を一括確認:

```bash
pixi run python workflow/scripts/validate_workflow.py
```

以下の3項目をチェックする:

1. **Docker イメージ** — `config/config.yaml` の `containers` に書かれた全イメージがローカルに存在するか。なければ `docker pull` コマンドを表示
2. **キャッシュディレクトリ** — `~/.boltz`, `~/.cache/colabfold` など model weights の置き場が存在するか
3. **入力ファイル** — `input/{tool}/input.yaml` の `samples:` に書かれた各サンプルの対応ファイルが存在するか

`snakemake -n` の前に実行しておくと「なぜか動かない」を事前に潰せる。

## キャッシュについて

初回実行時はモデル重みが自動ダウンロードされる（数GB）。

| ツール | キャッシュパス（config.yaml で変更可） | サイズ目安 |
|--------|--------------------------------------|-----------|
| Boltz | `~/.boltz` | ~2GB |
| ColabFold | `~/.cache/colabfold` | ~4GB |
| BoltzGen | `~/.cache/huggingface` | ~6GB |
| Triton JIT（Boltz/BoltzGen共用） | `~/.cache/triton` | ~数百MB |

2回目以降は Triton JIT キャッシュ（Boltz/BoltzGen）と JAX コンパイルキャッシュ（ColabFold）が再利用されるため、起動が速くなる。

## TODO / 将来検討

### HPC対応（Apptainer + SLURM）

大量サンプルを HPC クラスタで並列処理する場合の設計案。

**サンプルリストのファイル分割**

現在は `input/{tool}/input.yaml` の `samples:` リストに直接記載しているが、サンプルが多い場合はファイル参照方式に切り替えたい。

```yaml
# input/boltz/input.yaml（案）
sample_list: input/boltz/samples.txt   # 1行1サンプル名
```

- 1サンプル = 1ジョブ（最も細かい粒度）でも、N サンプルまとめて1ジョブにするバッチ方式でもよい
- Snakemake 8 の `--executor slurm` と組み合わせれば、`samples.txt` の行数分のジョブが自動投入される

**BoltzGen design YAML の自動生成**

現在は `{sample}_design.yaml` を手動で用意する必要がある。ターゲット構造と結合残基の情報から design YAML を自動生成するスクリプトがあると、大量サンプルへの対応が楽になる。

**その他の対応項目**
- `docker run` → `apptainer exec --nv --bind ...` の切り替え（`config.yaml` に `runner: docker/apptainer` を追加）
- Triton JIT キャッシュをノードローカルの scratch に向ける（ホームディレクトリの容量制限回避）
- MSA をネットワーク非接続環境で事前計算する方法の整備

## 開発ガイドライン

[CLAUDE.md](CLAUDE.md) を参照。

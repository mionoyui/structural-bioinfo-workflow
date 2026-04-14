# CLAUDE.md

このファイルはリポジトリでのAI支援開発のガイドラインを定める。

## プロジェクト概要

兄弟リポジトリ `structural-bioinfo-containers` で整備した4つの構造バイオインフォマティクスDockerコンテナを、Snakemakeで orchestrate するワークフロー。

| ツール | バージョン | 機能 | イメージ |
|--------|------------|------|---------|
| Boltz | 2.2.1 | 配列 → 構造予測 | `ghcr.io/mionoyui/boltz:2.2.1` |
| ColabFold | 1.6.1 | 配列 → 構造予測 (AlphaFold2) | `ghcr.io/mionoyui/colabfold:1.6.1` |
| ProteinMPNN | 1.0.1 | 構造 → 配列設計 (逆折り畳み) | `ghcr.io/mionoyui/proteinmpnn:1.0.1` |
| BoltzGen | 0.3.1 | バインダー設計 (環状ペプチド等) | `ghcr.io/mionoyui/boltzgen:0.3.1` |

## リポジトリレイアウト

```
config/config.yaml          # 唯一の設定ファイル（ここだけ編集すればよい）
workflow/rules/*.smk        # ツールごとのSnakemakeルール（1ファイル1ツール）
workflow/scripts/           # ヘルパースクリプト
input/{tool}/{sample}.*     # 入力ファイル（ツール名でサブディレクトリ分離）
results/{tool}/{sample}/    # 出力ファイル（gitignore対象）
logs/{tool}/{sample}/       # ログファイル（gitignore対象）
```

## 使い方

各ツールの `input/{tool}/input.yaml` にサンプルを追加するだけで対応するルールが発火する。
`config/config.yaml` は触らなくてよい（コンテナ・リソース設定のみ）。

```yaml
# input/colabfold/input.yaml
samples:
  - 1BJP_1    # input/colabfold/1BJP_1.fasta が必要
```

```yaml
# input/boltzgen/input.yaml
samples:
  - 8jjs      # input/boltzgen/8jjs.cif + 8jjs_design.yaml が必要
params:        # global config.yaml のデフォルト値を上書きする場合のみ記載
  budget: 50
```

対応する入力ファイルを `input/{tool}/` に置いてから実行:

```bash
# 実行前バリデーション（docker image・cache・入力ファイルの確認）
python workflow/scripts/validate_workflow.py

# ドライラン（実行計画の確認）
snakemake -n --cores 1

# DAGの可視化
snakemake --dag | dot -Tsvg > dag.svg

# 実行
snakemake --cores 1
```

## Snakemakeコーディング規約

- `rule all` 以外のすべてのルールに `log:` ディレクティブを付ける。
- `params:` でDockerのボリュームパスを組み立てるときは `lambda wc, input:` / `lambda wc, output:` + `os.path.abspath()` を使う。絶対パスをハードコードしない。
- 中間ファイルは `temp()` でマーク（不要なディスク消費を防ぐ）。
- 高コストな出力は `protected()` でマーク（誤削除防止）。

## Docker Runパターン（全ルール共通）

以下のパターンから逸脱しないこと:

```bash
mkdir -p {params.output_dir}           # 必ずdocker runの前にホスト側でディレクトリを作る
docker run --rm {params.gpu_flag} \
    [--shm-size={params.shm_size}] \   # Boltz/ColabFold/BoltzGen必須、ProteinMPNN不要
    --user $(id -u):$(id -g) \         # 非rootで実行（Snakemakeのutime対策）
    -v /etc/passwd:/etc/passwd:ro \    # getpwuid()エラー対策
    [-e NUMBA_CACHE_DIR=/tmp] \        # CUDA 13ツール（Boltz/BoltzGen）必須
    [-e TRITON_CACHE_DIR=/tmp] \       # CUDA 13ツール（Boltz/BoltzGen）必須
    [-e TORCHINDUCTOR_CACHE_DIR=/tmp] \# CUDA 13ツール（Boltz/BoltzGen）必須
    [-e XDG_CACHE_HOME=/tmp] \         # CUDA 13ツール（Boltz/BoltzGen）必須
    [-v {cache_host}:/models/{tool}] \ # Boltz/ColabFold/BoltzGenのみ（/models/以下に統一）
    [-e TOOL_CACHE_ENV=/models/{tool}]\# キャッシュパスをCLI flagまたはenv varで明示指定
    -v {input_dir}:/input:ro \         # BoltzGenは /work/input
    -v {output_dir}:/output \          # BoltzGenは /work/results
    {image} \
    {command} {args} \
> {log} 2>&1                           # stdoutとstderrを両方logへ
```

### なぜこのパターンか

**`--user $(id -u):$(id -g)` + `/etc/passwd` マウント**
- Dockerがrootでファイルを生成するとSnakemakeが`utime()`で失敗する
- パスワードファイルなしだと`getpwuid(): uid not found`エラーになる

**`mkdir -p {output_dir}` を先に実行**
- 先に作らないとDockerがrootでディレクトリを作成し、その後の書き込みが失敗する

**キャッシュを `/models/` 以下にマウント**
- ホームディレクトリ（`/root/`や`/home/`）はコンテナ内に存在しない
- CLI flag（`--cache`, `--data`）や環境変数（`HF_HOME`）でマウント先を明示指定する

**CUDA 13ツールのキャッシュ環境変数（Boltz/BoltzGen）**
- 非rootユーザーで実行するとNumba/Triton/cuequivarianceが`~/.cache`への書き込みを試みてPermissionErrorになる
- `TRITON_CACHE_DIR`: `~/.cache/triton` をホストからマウントして永続化（2回目以降の起動が速くなる）
- `NUMBA_CACHE_DIR`, `TORCHINDUCTOR_CACHE_DIR`, `XDG_CACHE_HOME`: `/tmp` でセッション内のみキャッシュ

**ColabFold JAX コンパイルキャッシュ**
- `JAX_COMPILATION_CACHE_DIR=/models/colabfold/jax_cache` を設定することで XLA JIT コンパイル結果を永続化
- 既存の colabfold キャッシュマウント（`/models/colabfold`）内に置くため、追加マウント不要
- 未設定だと毎回コンパイルが走り、初回と同じ待ち時間が発生する

### ツール別の差異早見表

| 項目 | Boltz | ColabFold | ProteinMPNN | BoltzGen |
|------|-------|-----------|-------------|----------|
| `--shm-size` | 必須 | 必須 | 不要 | 必須 |
| CUDA 13 env vars | 必須 | 不要 | 不要 | 必須 |
| TF/JAX env vars | 不要 | 必須 | 不要 | 不要 |
| キャッシュマウント | `~/.boltz`→`/models/boltz` | `~/.cache/colabfold`→`/models/colabfold` | なし | `~/.cache/huggingface`→`/models/huggingface` |
| キャッシュ指定方法 | `--cache /models/boltz` | `--data /models/colabfold` | — | `-e HF_HOME=/models/huggingface` |
| input mount | `/input` | `/input` | `/input` | `/work/input` |
| output mount | `/output` | `/output` | `/output` | `/work/results` |

## コンテナ固有の注意事項

### Boltz (CUDA 13, ドライバ >= 575)

- キャッシュマウント: `~/.boltz` → `/models/boltz`（`--cache /models/boltz` で指定）
- `--shm-size=8g` が必須
- **Numba/Tritonキャッシュ環境変数が必須**: `NUMBA_CACHE_DIR=/tmp`, `TRITON_CACHE_DIR=/tmp`, `TORCHINDUCTOR_CACHE_DIR=/tmp`, `XDG_CACHE_HOME=/tmp`
- コマンド: `boltz predict /input/{sample}.fasta --out_dir /output --cache /models/boltz`
- 出力パス: `/output/boltz_results_{stem}/predictions/{stem}/{stem}_model_0.cif`
  - **`stem` = FASTAファイル名の拡張子なし部分** → 入力FASTAは必ず `{sample}.fasta` と命名する
- runtime imageに `gcc` と `libc6-dev` が必要（Triton JITコンパイル用）→ コンテナ側で対処済み

### ColabFold (CUDA 12, ドライバ >= 525)

- キャッシュマウント: `~/.cache/colabfold` → `/models/colabfold`（`--data /models/colabfold` で指定）（~4GB、JAX JITキャッシュ含む）
- `--shm-size=8g` が必須
- WSL2では以下の環境変数が必要（bare Linuxでも渡して問題ない）:
  ```
  TF_FORCE_UNIFIED_MEMORY=1
  XLA_PYTHON_CLIENT_MEM_FRACTION=4.0
  XLA_PYTHON_CLIENT_ALLOCATOR=platform
  TF_FORCE_GPU_ALLOW_GROWTH=true
  ```
- TF + JAX の CUDA plugin 二重登録によるsegfaultはコンテナ内のラッパースクリプトで解決済み。Snakemakeルール側で回避策を追加しないこと。
- **完了センチネル**: `{sample}.done.txt`
- **rank suffix不定問題**: 最上位PDBのファイル名に含まれる `_model_N_seed_000` はモデル選択に依存して変わる。Snakemakeの primary output は `{sample}.done.txt` にし、downstream rulesでは `rank_001` を含むファイルを glob して取得する。

### ProteinMPNN (CUDA 12, ドライバ >= 525)

- キャッシュマウント: **不要**（モデル重みはコンテナイメージに同梱）
- コマンド: `python /app/ProteinMPNN/protein_mpnn_run.py --pdb_path /input/{sample}.pdb --out_folder /output`
- 出力: `{out_folder}/seqs/{stem}.fa`

### BoltzGen (CUDA 13, ドライバ >= 575)

- キャッシュマウント: `~/.cache/huggingface` → `/models/huggingface`（`-e HF_HOME=/models/huggingface` で指定）（~6GB）
- `--shm-size=8g` が必須
- **Numba/Tritonキャッシュ環境変数が必須**（Boltzと同様）: `NUMBA_CACHE_DIR=/tmp`, `TRITON_CACHE_DIR=/tmp`, `TORCHINDUCTOR_CACHE_DIR=/tmp`, `XDG_CACHE_HOME=/tmp`
- **コマンド**: `boltzgen run {yaml} --output /work/results --num_designs {n} --budget {b}`
- **内部6ステップパイプラインは単一`docker run`で実行する**。BoltzGenの内部configが `/work/input/` と `/work/results/` への絶対パスを生成するため、ステップ間をSnakemake rulesに分割すると内部パスが壊れる。
- **ボリュームマウントパスは固定**: 必ず `-v {host_input_dir}:/work/input:ro -v {host_work_dir}:/work/results` とする。他のパスを使ってはならない。
- **パス書き換えが必須**: `prepare_boltzgen_input.py`（`checkpoint prepare_boltzgen`）がCIF内のパスをコンテナ内部パス `/work/input/{sample}.cif` に書き換えてから `boltzgen_design` ルールが実行される。

## 既知の問題

1. **BoltzGen HuggingFace snapshotハッシュ** — コンテナ内部の生成configに `~/.cache/huggingface/hub/datasets--boltzgen--inference-data/snapshots/{hash}/` が含まれる。モデル更新でハッシュが変わった場合は `moldir not found` エラーが出る。その際はキャッシュディレクトリを確認してハッシュを更新すること。

2. **ColabFold rank model suffix** — 最上位PDBの `_model_N` 部分はモデル選択に依存する。Primary outputを `done.txt` にするのはこのため。

3. **Boltz output stem** — 出力サブディレクトリ名はFASTAのbasename（拡張子なし）になる。`{sample}.fasta` という命名規則を守ること。

4. **WSL2 GPU確認** — 全コンテナはホスト側 `nvidia-container-toolkit` が必要。動作確認: `docker run --rm --gpus all nvidia/cuda:12.6-base-ubuntu22.04 nvidia-smi`

## Gitワークフロー

- `main` ブランチ: 安定版・タグリリースのみ
- フィーチャーブランチ: `feature/{description}` → PRでマージ
- `results/`・`logs/` はコミットしない（.gitignore済み）
- 兄弟リポジトリのコンテナバージョンが上がったら `config/config.yaml` の `containers` セクションを更新する

import os


checkpoint prepare_boltzgen:
    """BoltzGen実行前の入力ステージング。
    CIFをステージングディレクトリにコピーし、design YAML内のパスを
    コンテナ内部パス（/work/input/）に書き換える。
    input.yaml もステージングディレクトリにコピーする（結果との紐づけ用）。
    """
    input:
        cif="input/boltzgen/{sample}.cif",
        design_yaml="input/boltzgen/{sample}_design.yaml",
        config="input/boltzgen/input.yaml",
    output:
        staged_cif=f"results/boltzgen/{RUN_ID}/{{sample}}/input/{{sample}}.cif",
        staged_yaml=f"results/boltzgen/{RUN_ID}/{{sample}}/input/{{sample}}_design.yaml",
        config_copy=f"results/boltzgen/{RUN_ID}/{{sample}}/input.yaml",
    log:
        f"logs/boltzgen/{RUN_ID}/{{sample}}/prepare.log",
    script:
        "../scripts/prepare_boltzgen_input.py"


rule boltzgen_design:
    """BoltzGenの6ステップパイプラインを単一のDockerコンテナ実行で行う。
    BoltzGenの内部configが /work/input/ と /work/results/ への絶対パスを
    生成するため、全ステップを1ルールに統合する。
    """
    input:
        staged_cif=f"results/boltzgen/{RUN_ID}/{{sample}}/input/{{sample}}.cif",
        staged_yaml=f"results/boltzgen/{RUN_ID}/{{sample}}/input/{{sample}}_design.yaml",
        config_copy=f"results/boltzgen/{RUN_ID}/{{sample}}/input.yaml",
    output:
        metrics_csv=f"results/boltzgen/{RUN_ID}/{{sample}}/work/final_ranked_designs/final_designs_metrics_{{budget}}.csv",
        ranked_dir=directory(
            f"results/boltzgen/{RUN_ID}/{{sample}}/work/final_ranked_designs/final_{{budget}}_designs"
        ),
    log:
        f"logs/boltzgen/{RUN_ID}/{{sample}}/boltzgen_budget{{budget}}.log",
    params:
        image=config["containers"]["boltzgen"]["image"],
        gpu_flag=config["resources"]["gpu_flag"],
        shm_size=config["resources"]["shm_size"],
        cache_hf=config["resources"]["cache"]["huggingface"],
        cache_triton=config["resources"]["cache"]["triton"],
        num_designs=config["params"]["boltzgen"]["num_designs"],
        budget=config["params"]["boltzgen"]["budget"],
        input_dir=lambda wc: os.path.abspath(
            f"results/boltzgen/{RUN_ID}/{wc.sample}/input"
        ),
        work_dir=lambda wc: os.path.abspath(
            f"results/boltzgen/{RUN_ID}/{wc.sample}/work"
        ),
    shell:
        """
        mkdir -p $(dirname {log}) {params.input_dir} {params.work_dir}
        docker run --rm {params.gpu_flag} \
            --shm-size={params.shm_size} \
            --user $(id -u):$(id -g) \
            -v /etc/passwd:/etc/passwd:ro \
            -e NUMBA_CACHE_DIR=/tmp \
            -e TRITON_CACHE_DIR=/models/triton \
            -e TORCHINDUCTOR_CACHE_DIR=/tmp \
            -e XDG_CACHE_HOME=/tmp \
            -e HF_HOME=/models/huggingface \
            -v {params.cache_hf}:/models/huggingface \
            -v {params.cache_triton}:/models/triton \
            -v {params.input_dir}:/work/input:ro \
            -v {params.work_dir}:/work/results \
            {params.image} \
            boltzgen run /work/input/{wildcards.sample}_design.yaml \
                --output /work/results \
                --num_designs {params.num_designs} \
                --budget {params.budget} \
        > {log} 2>&1
        """

import os


rule boltz_predict:
    input:
        fasta="input/boltz/{sample}.fasta",
        config="input/boltz/input.yaml",
    output:
        cif=f"results/boltz/{RUN_ID}/{{sample}}/boltz_results_{{sample}}/predictions/{{sample}}/{{sample}}_model_0.cif",
        conf=f"results/boltz/{RUN_ID}/{{sample}}/boltz_results_{{sample}}/predictions/{{sample}}/confidence_{{sample}}_model_0.json",
        config_copy=f"results/boltz/{RUN_ID}/{{sample}}/input.yaml",
    log:
        f"logs/boltz/{RUN_ID}/{{sample}}/boltz.log",
    params:
        image=config["containers"]["boltz"]["image"],
        gpu_flag=config["resources"]["gpu_flag"],
        shm_size=config["resources"]["shm_size"],
        cache_boltz=config["resources"]["cache"]["boltz"],
        cache_triton=config["resources"]["cache"]["triton"],
        acc=config["params"]["boltz"]["accelerator"],
        recycling=config["params"]["boltz"]["recycling_steps"],
        diffusion=config["params"]["boltz"]["diffusion_samples"],
        extra=config["params"]["boltz"]["extra_args"],
        input_dir=lambda wc, input: os.path.abspath(os.path.dirname(input.fasta)),
        output_dir=lambda wc, output: os.path.abspath(
            os.path.join(os.path.dirname(output.cif), "..", "..", "..")
        ),
    shell:
        """
        mkdir -p $(dirname {log}) {params.output_dir}
        cp {input.config} {output.config_copy}
        docker run --rm {params.gpu_flag} \
            --shm-size={params.shm_size} \
            --user $(id -u):$(id -g) \
            -v /etc/passwd:/etc/passwd:ro \
            -e NUMBA_CACHE_DIR=/tmp \
            -e TRITON_CACHE_DIR=/models/triton \
            -e TORCHINDUCTOR_CACHE_DIR=/tmp \
            -e XDG_CACHE_HOME=/tmp \
            -v {params.cache_boltz}:/models/boltz \
            -v {params.cache_triton}:/models/triton \
            -v {params.input_dir}:/input:ro \
            -v {params.output_dir}:/output \
            {params.image} \
            boltz predict /input/{wildcards.sample}.fasta \
                --out_dir /output \
                --cache /models/boltz \
                --accelerator {params.acc} \
                --recycling_steps {params.recycling} \
                --diffusion_samples {params.diffusion} \
                --use_msa_server \
                --override \
                {params.extra} \
        > {log} 2>&1
        """

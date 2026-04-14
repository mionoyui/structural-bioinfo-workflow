import os


rule colabfold_predict:
    input:
        fasta="input/colabfold/{sample}.fasta",
        config="input/colabfold/input.yaml",
    output:
        done=f"results/colabfold/{RUN_ID}/{{sample}}/{{sample}}.done.txt",
        config_copy=f"results/colabfold/{RUN_ID}/{{sample}}/input.yaml",
    log:
        f"logs/colabfold/{RUN_ID}/{{sample}}/colabfold.log",
    params:
        image=config["containers"]["colabfold"]["image"],
        gpu_flag=config["resources"]["gpu_flag"],
        shm_size=config["resources"]["shm_size"],
        cache_cf=config["resources"]["cache"]["colabfold"],
        num_recycle=config["params"]["colabfold"]["num_recycle"],
        num_models=config["params"]["colabfold"]["num_models"],
        extra=config["params"]["colabfold"]["extra_args"],
        input_dir=lambda wc, input: os.path.abspath(os.path.dirname(input.fasta)),
        output_dir=lambda wc, output: os.path.abspath(os.path.dirname(output.done)),
    shell:
        """
        mkdir -p $(dirname {log}) {params.output_dir}
        cp {input.config} {output.config_copy}
        docker run --rm {params.gpu_flag} \
            --shm-size={params.shm_size} \
            --user $(id -u):$(id -g) \
            -v /etc/passwd:/etc/passwd:ro \
            -v {params.cache_cf}:/models/colabfold \
            -v {params.input_dir}:/input:ro \
            -v {params.output_dir}:/output \
            -e TF_FORCE_UNIFIED_MEMORY=1 \
            -e XLA_PYTHON_CLIENT_MEM_FRACTION=4.0 \
            -e XLA_PYTHON_CLIENT_ALLOCATOR=platform \
            -e TF_FORCE_GPU_ALLOW_GROWTH=true \
            -e JAX_COMPILATION_CACHE_DIR=/models/colabfold/jax_cache \
            {params.image} \
            colabfold_batch \
                --data /models/colabfold \
                --num-recycle {params.num_recycle} \
                --num-models {params.num_models} \
                {params.extra} \
                /input/{wildcards.sample}.fasta \
                /output \
        > {log} 2>&1
        """

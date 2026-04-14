import os


rule proteinmpnn_design:
    input:
        pdb="input/proteinmpnn/{sample}.pdb",
        config="input/proteinmpnn/input.yaml",
    output:
        fasta=f"results/proteinmpnn/{RUN_ID}/{{sample}}/seqs/{{sample}}.fa",
        config_copy=f"results/proteinmpnn/{RUN_ID}/{{sample}}/input.yaml",
    log:
        f"logs/proteinmpnn/{RUN_ID}/{{sample}}/proteinmpnn.log",
    params:
        image=config["containers"]["proteinmpnn"]["image"],
        gpu_flag=config["resources"]["gpu_flag"],
        num_seq=config["params"]["proteinmpnn"]["num_seq_per_target"],
        sampling_temp=config["params"]["proteinmpnn"]["sampling_temp"],
        extra=config["params"]["proteinmpnn"]["extra_args"],
        input_dir=lambda wc, input: os.path.abspath(os.path.dirname(input.pdb)),
        output_dir=lambda wc, output: os.path.abspath(
            os.path.join(os.path.dirname(output.fasta), "..")
        ),
    shell:
        """
        mkdir -p $(dirname {log}) {params.output_dir}
        cp {input.config} {output.config_copy}
        docker run --rm {params.gpu_flag} \
            --user $(id -u):$(id -g) \
            -v /etc/passwd:/etc/passwd:ro \
            -v {params.input_dir}:/input:ro \
            -v {params.output_dir}:/output \
            {params.image} \
            python /app/ProteinMPNN/protein_mpnn_run.py \
                --pdb_path /input/{wildcards.sample}.pdb \
                --out_folder /output \
                --num_seq_per_target {params.num_seq} \
                --sampling_temp {params.sampling_temp} \
                {params.extra} \
        > {log} 2>&1
        """

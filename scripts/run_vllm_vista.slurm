#!/bin/bash
#SBATCH -A TG-NAIRR250444
#SBATCH --time=48:00:00
#SBATCH -o rtx-%J.out
#SBATCH -e rtx-%J.out
#SBATCH -N 1
#SBATCH -n 1
#SBATCH -p gh
#SBATCH --mail-user=fl374@rutgers.edu
#SBATCH --mail-type=all

bash run_vllm_vista.sh

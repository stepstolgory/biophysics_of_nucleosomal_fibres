#!/bin/bash
# Cluster settings for the Slurm scripts in scripts/slurm/. Fill these in once for your cluster.
# Both submit scripts read this file, and so does every job when it starts.
#
# Any of them can also be set for one submission only, for example:
#   TIME_SWEEP=02:00:00 scripts/slurm/submit_sweep.sh sweeps/sweep05
#
# An empty value means "not given", so Slurm uses the cluster's default for it.
# `sinfo -s` lists the partitions and their time limits, `sacctmgr show assoc user=$USER` your accounts.

PARTITION=${PARTITION:-long} # --partition
ACCOUNT=${ACCOUNT:-}     # --account (only if the cluster wants one)
QOS=${QOS:-}             # --qos (only if the cluster wants one)

# Wall time per task (one id for the starting configurations, one job for a sweep).
# A task still running at its limit is stopped and leaves no final file, so it is redone next time
# you submit. Slurm starts short jobs sooner, so lower these once you know how long runs take
# (sacct shows it, see the README).
TIME_IC=${TIME_IC:-08:00:00}       # set-up + untangle for one id
TIME_SWEEP=${TIME_SWEEP:-04:00:00} # one production job (15 million steps took about 1 hour on the walk-in server)

# Memory per task. A 20-nucleosome run needs well under 1 GB.
MEM_PER_CPU=${MEM_PER_CPU:-1G}

# Most tasks of one submission running at once (the %N at the end of --array).
# Other people use the cluster too, so don't fill it.
MAX_AT_ONCE=${MAX_AT_ONCE:-40}

# LAMMPS executable, relative to the repo root (your own build, as on the walk-in server)
LMP=${LMP:-LAMMPS/lmp_mpi}

# How each job starts LAMMPS. Empty runs the executable directly, as the bash scripts do.
# If LAMMPS stops at the very start of a job with an MPI or PMI error, try LAUNCH="srun".
LAUNCH=${LAUNCH:-}

# Commands every job runs before LAMMPS, for example `module load openmpi` if your LAMMPS build
# needs a module to find its MPI library. Nothing is needed for now.
job_env() {
  :
}

#!/bin/bash
#SBATCH --job-name=sweep
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1

# One task of a sweep array: runs one job of a sweep folder made by scripts/make_sweep.sh.
# The job number is the array task number. This is one loop of scripts/run_sweep.sh as a Slurm job.
#
# Don't submit this by hand. scripts/slurm/submit_sweep.sh works out which jobs still need
# running and passes the partition, time, output file and these arguments:
#   LMP SWEEP_DIR NSTEPS      (NSTEPS may be empty: then production.lammps decides)
#
# The screen output of the job goes to stdout.out in its run folder, next to log.out, as with
# run_sweep.sh. A job counts as finished when its run folder has final.data.

say() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*"; }
fail() {
  say "Error: $*"
  exit 1
}

[[ -n ${SLURM_ARRAY_TASK_ID:-} ]] || fail "submit this with scripts/slurm/submit_sweep.sh, not by hand"
(($# == 3)) || fail "expected 3 arguments (LMP SWEEP_DIR NSTEPS), got $#"
[[ -f scripts/lammps/production.lammps ]] || fail "the job did not start in the repo root ($PWD)"

LMP=$1
SWEEP_DIR=$2
NSTEPS=$3
job=$SLURM_ARRAY_TASK_ID

# shellcheck source=scripts/slurm/settings.sh
source scripts/slurm/settings.sh
job_env
read -ra launch <<<"$LAUNCH"

# One core per run. This stops a LAMMPS build with OpenMP from starting extra threads.
export OMP_NUM_THREADS=1

# jobs.txt columns: job E I wrapEuniform rep start run_dir
row=$(awk -v j="$job" '!/^#/ && $1 == j' "$SWEEP_DIR/jobs.txt")
[[ -n $row ]] || fail "job $job is not in $SWEEP_DIR/jobs.txt"
read -r _ E I W T rep start run_dir <<<"$row"

if [[ -f $run_dir/final.data ]]; then
  say "job $job already finished, nothing to do"
  exit 0
fi
# LAMMPS stops with a poor error (or none) if either is missing, so check here
[[ -f $start ]] || fail "job $job: starting configuration $start is missing"
[[ -f seeds/seed_${rep}.lammps ]] || fail "job $job: seeds/seed_${rep}.lammps is missing"

mkdir -p "$run_dir"

cmd=("${launch[@]}" "$LMP" -in scripts/lammps/production.lammps -var sweep "$SWEEP_DIR" -var job "$job" -log none)
[[ -n $NSTEPS ]] && cmd+=(-var nsteps "$NSTEPS")

say "job $job started (Slurm job ${SLURM_ARRAY_JOB_ID}_${job} on $(hostname)): E $E, I $I, wrapEuniform $W, rep $rep"
say "run folder: $run_dir"

# /dev/null as input, so nothing can sit waiting for standard input
"${cmd[@]}" </dev/null >"$run_dir/stdout.out" 2>&1
rc=$? # saved straight away, before anything else can change $?
say "job $job ended with exit code $rc"

[[ -f $run_dir/final.data ]] ||
  fail "job $job did not write final.data. The reason is at the end of $run_dir/log.out and $run_dir/stdout.out"

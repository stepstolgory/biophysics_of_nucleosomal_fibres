#!/bin/bash
#SBATCH --job-name=ics
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1

# One task of the starting-configuration array: set-up, then untangle, for one id.
# The id is the array task number. This is prepare_id from scripts/run_full_sweep.sh as a Slurm job.
#
# Don't submit this by hand. scripts/slurm/submit_ics.sh does the checks, makes the seeds and
# structures, and passes the partition, time, output file and these arguments:
#   LMP ICDIR STAGES SETUP_ARGS UNTANGLE_ARGS
#
# A stage is skipped if its output already exists, so a task that runs again carries on
# where it stopped.

say() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*"; }
fail() {
  say "Error: $*"
  exit 1
}

[[ -n ${SLURM_ARRAY_TASK_ID:-} ]] || fail "submit this with scripts/slurm/submit_ics.sh, not by hand"
(($# == 5)) || fail "expected 5 arguments (LMP ICDIR STAGES SETUP_ARGS UNTANGLE_ARGS), got $#"
[[ -f scripts/lammps/setup.lammps ]] || fail "the job did not start in the repo root ($PWD)"

LMP=$1
ICDIR=$2
read -ra stages <<<"$3"
read -ra setup_args <<<"$4"
read -ra untangle_args <<<"$5"
id=$SLURM_ARRAY_TASK_ID
IC=${ICDIR}/ # prefix for paths, so the default shows as init_configs/... and not ./init_configs/...
[[ $ICDIR == . ]] && IC=""

# shellcheck source=scripts/slurm/settings.sh
source scripts/slurm/settings.sh
job_env
read -ra launch <<<"$LAUNCH"

# One core per run. This stops a LAMMPS build with OpenMP from starting extra threads.
export OMP_NUM_THREADS=1

setup_out=${IC}init_configs/init_config_${id}.init
untangle_out=${IC}init_configs/untangled/init_config_${id}.init
logs=${IC}init_configs/logs

# LAMMPS does not make folders, and stops with a poor error if one is missing
mkdir -p "$logs" "${IC}init_configs/untangled"

say "id $id: Slurm job ${SLURM_ARRAY_JOB_ID}_${id} on $(hostname), stages: ${stages[*]}"

for stage in "${stages[@]}"; do
  case $stage in
  setup)
    if [[ -f $setup_out ]]; then
      say "id $id: set-up already done, keeping $setup_out"
      continue
    fi
    say "id $id: set-up started"
    "${launch[@]}" "$LMP" -in scripts/lammps/setup.lammps -var id "$id" -var icdir "$ICDIR" -log none "${setup_args[@]}" \
      </dev/null >"$logs/stdout_setup_${id}.out" 2>&1
    rc=$? # saved straight away, before anything else can change $?
    [[ -f $setup_out ]] ||
      fail "id $id: set-up FAILED (exit code $rc). See $logs/stdout_setup_${id}.out and ${IC}init_configs/log_initial_${id}.out"
    say "id $id: set-up finished"
    ;;

  untangle)
    if [[ -f $untangle_out ]]; then
      say "id $id: untangle already done, keeping $untangle_out"
      continue
    fi
    [[ -f $setup_out ]] || fail "id $id: untangle starts from $setup_out, which does not exist"
    say "id $id: untangle started"
    "${launch[@]}" "$LMP" -in scripts/lammps/untangle.lammps -var id "$id" -var icdir "$ICDIR" -log none "${untangle_args[@]}" \
      </dev/null >"$logs/stdout_untangle_${id}.out" 2>&1
    rc=$?
    [[ -f $untangle_out ]] ||
      fail "id $id: untangle FAILED (exit code $rc). See $logs/stdout_untangle_${id}.out and $logs/log_untangle_${id}.out"
    say "id $id: untangle finished"
    ;;

  *)
    fail "unknown stage '$stage'"
    ;;
  esac
done

say "id $id: all done"

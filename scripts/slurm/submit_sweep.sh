#!/bin/bash

# Slurm version of scripts/run_sweep.sh: runs every job of a sweep as its own single-core task
# of a Slurm job array. The array task number is the job number in jobs.txt.
#
# Usage (on the login node, from the repo root):
#   scripts/slurm/submit_sweep.sh SWEEP_DIR [MAX_AT_ONCE]
# Example:
#   scripts/make_sweep.sh -n sweep05 -E "1.0 2.0 3.0" -I "0.2 0.6" -W "20.0" -r 1 -s init_configs/20_nuc_IC
#   scripts/slurm/submit_sweep.sh sweeps/sweep05
#
# Like run_sweep.sh, a job counts as finished when its run folder has final.data, so running this
# again only submits the jobs that never finished (crashed, or stopped at the time limit).
# It refuses to submit while tasks of the same sweep are still queued or running.
#
# Settings from the environment (cluster settings such as the partition are in settings.sh):
#   MAX_AT_ONCE  most tasks running at once, if not given as the second argument   (settings.sh)
#   NSTEPS       production steps for every job, empty = production.lammps decides  (empty)
#   AFTER        Slurm job id to wait for, e.g. the array from submit_ics.sh. The   (empty)
#                sweep then starts once that job has ended, whatever its result.
#                Jobs whose starting configuration still does not exist then stop
#                straight away with a clear message, and the others run.
#   DRY_RUN      1 = do the checks and print the sbatch command, but don't submit   0
#
# Where things go:
#   SWEEP_DIR/runs/<run>/      log.out, stdout.out, dump.nucleosomes, final.data (as with run_sweep.sh)
#   SWEEP_DIR/slurm_logs/      one short file per task (job_<job>_<slurm id>.out) saying when it
#                              started, where, and how it ended, plus submissions.txt
#
# To stop it:  scancel -n sweep_<sweep name>   (finished jobs keep their files)

if [[ ! -f scripts/slurm/settings.sh || ! -f scripts/lammps/production.lammps ]]; then
  echo "Error: run this from the repo root" >&2
  exit 1
fi
# shellcheck source=scripts/slurm/settings.sh
source scripts/slurm/settings.sh
# shellcheck source=scripts/slurm/common.sh
source scripts/slurm/common.sh

SWEEP_DIR=${1%/}
MAX_AT_ONCE=${2:-$MAX_AT_ONCE}
NSTEPS=${NSTEPS:-}
AFTER=${AFTER:-}
DRY_RUN=${DRY_RUN:-0}

###############################################
# Checks
###############################################

if [[ -z $SWEEP_DIR ]]; then
  echo "Usage: $0 SWEEP_DIR [MAX_AT_ONCE]   (for example: $0 sweeps/sweep05 40)" >&2
  exit 1
fi

[[ $MAX_AT_ONCE =~ ^[1-9][0-9]*$ ]] || fail "MAX_AT_ONCE must be a whole number above 0 (it is '$MAX_AT_ONCE')"
[[ -z $NSTEPS || $NSTEPS =~ ^[1-9][0-9]*$ ]] || fail "NSTEPS must be a whole number above 0 (it is '$NSTEPS')"
[[ -z $AFTER || $AFTER =~ ^[0-9]+(:[0-9]+)*$ ]] || fail "AFTER must be a Slurm job id like 12345 (it is '$AFTER')"
[[ -f $SWEEP_DIR/jobs.txt ]] || fail "$SWEEP_DIR/jobs.txt not found. Make the sweep with scripts/make_sweep.sh first"
[[ -x $LMP ]] || fail "LAMMPS not found at $LMP (set LMP=... here or in scripts/slurm/settings.sh)"

name="sweep_$(basename "$SWEEP_DIR")"

###############################################
# Which jobs still need running
###############################################

total=0
todo=()
finished=0
no_start=()
# jobs.txt columns: job E I wrapEuniform unwrap rep start run_dir
while read -r job _ _ _ _ rep start run_dir; do
  [[ -z $job || $job == \#* ]] && continue
  total=$((total + 1))

  if [[ -f $run_dir/final.data ]]; then
    finished=$((finished + 1))
    continue
  fi
  [[ -f seeds/seed_${rep}.lammps ]] || fail "job $job needs seeds/seed_${rep}.lammps, which does not exist"
  if [[ ! -f $start ]]; then
    no_start+=("$job")
    # Without AFTER nothing will make the file, so leave the job out, as run_sweep.sh does
    [[ -z $AFTER ]] && continue
  fi
  todo+=("$job")
done <"$SWEEP_DIR/jobs.txt"

say "$SWEEP_DIR: $total jobs, $finished already finished"
if ((${#no_start[@]} > 0)); then
  if [[ -z $AFTER ]]; then
    echo "Left out, as their starting configuration is missing: jobs $(to_ranges "${no_start[@]}")" >&2
  else
    echo "Note: jobs $(to_ranges "${no_start[@]}") have no starting configuration yet. They should appear by the time job $AFTER ends." >&2
  fi
fi
if ((${#todo[@]} == 0)); then
  say "nothing to submit"
  exit 0
fi

array=$(to_ranges "${todo[@]}")
check_slurm "$name" "${todo[${#todo[@]} - 1]}"

# Every job of a sweep should have the same length, so warn if an earlier submission used another
mkdir -p "$SWEEP_DIR/slurm_logs"
record=$SWEEP_DIR/slurm_logs/submissions.txt
this_nsteps="nsteps=${NSTEPS:-default}"
if [[ -f $record ]]; then
  others=$(awk -v n="$this_nsteps" '!/^#/ && $6 != n {print $6}' "$record" | sort -u | paste -sd ' ' -)
  [[ -n $others ]] &&
    echo "Warning: earlier submissions of this sweep used $others but this one uses $this_nsteps (see $record)" >&2
fi
warn_uncommitted

###############################################
# Submit
###############################################

make_slurm_opts "$TIME_SWEEP"
slurm_opts+=(
  --job-name="$name"
  --array="${array}%${MAX_AT_ONCE}"
  --output="$SWEEP_DIR/slurm_logs/job_%a_%A.out"
)
# afterany: start once that job has ended, whatever happened to it
[[ -n $AFTER ]] && slurm_opts+=(--dependency="afterany:$AFTER")

jobid=$(submit "${slurm_opts[@]}" scripts/slurm/sweep_task.sbatch "$LMP" "$SWEEP_DIR" "$NSTEPS") ||
  fail "sbatch failed (see its message above)"
jobid=${jobid%%;*} # --parsable prints "id" or "id;cluster"
[[ $DRY_RUN == 1 ]] && exit 0

record_submission "$record" "$jobid" "$array%$MAX_AT_ONCE" "$this_nsteps"

echo
say "submitted ${#todo[@]} jobs ($array) as Slurm job $jobid, at most $MAX_AT_ONCE at once"
[[ -n $AFTER ]] && echo "They wait until Slurm job $AFTER has ended."
echo "  queue:      squeue -u $USER -n $name"
echo "  results:    sacct -j $jobid -X --format=JobID,State,ExitCode,Elapsed,NodeList"
echo "  task logs:  $SWEEP_DIR/slurm_logs/"
echo "  cancel:     scancel $jobid"
echo "Run this script again at any time: it only submits jobs that have no final.data."

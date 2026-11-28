#!/bin/bash
# Functions shared by submit_ics.sh and submit_sweep.sh. Not meant to be run on its own.

say() { echo "$(date '+%H:%M:%S')  $*"; }
fail() {
  echo "Error: $*" >&2
  exit 1
}

# Turns a sorted list of numbers into the short form --array wants: 1 2 3 5 7 8 -> 1-3,5,7-8
to_ranges() {
  local out="" start="" prev="" n
  for n in "$@"; do
    if [[ -z $start ]]; then
      start=$n
    elif ((n != prev + 1)); then
      out+="${out:+,}$start"
      ((prev > start)) && out+="-$prev"
      start=$n
    fi
    prev=$n
  done
  if [[ -n $start ]]; then
    out+="${out:+,}$start"
    ((prev > start)) && out+="-$prev"
  fi
  echo "$out"
}

# sbatch options that every submission uses, from settings.sh. Sets the array slurm_opts.
make_slurm_opts() {
  local time=$1
  slurm_opts=(--parsable --chdir="$PWD" --ntasks=1 --cpus-per-task=1 --time="$time")
  [[ -n $PARTITION ]] && slurm_opts+=(--partition="$PARTITION")
  [[ -n $ACCOUNT ]] && slurm_opts+=(--account="$ACCOUNT")
  [[ -n $QOS ]] && slurm_opts+=(--qos="$QOS")
  [[ -n $MEM_PER_CPU ]] && slurm_opts+=(--mem-per-cpu="$MEM_PER_CPU")
}

# Common checks before submitting. Stops if Slurm is missing, if a task with the same job name is
# already queued or running (the two would run the same ids or jobs), or if an array number is too
# big for this cluster.
check_slurm() {
  local name=$1 highest=$2 queued max
  if [[ $DRY_RUN == 1 ]]; then
    return 0
  fi
  command -v sbatch >/dev/null || fail "sbatch not found. Run this on the cluster's login node"
  queued=$(squeue -h -u "$USER" -n "$name" -o "%i" 2>/dev/null | paste -sd ' ' -)
  [[ -z $queued ]] ||
    fail "Slurm job(s) named $name are already queued or running: $queued
Wait for them to end (squeue -u $USER -n $name), or cancel them (scancel -n $name), then run this again"
  # Array numbers must be below MaxArraySize (1001 unless the cluster changed it)
  max=$(scontrol show config 2>/dev/null | awk '$1 == "MaxArraySize" {print $3}')
  if [[ $max =~ ^[0-9]+$ ]] && ((highest >= max)); then
    fail "the highest array number would be $highest, but this cluster only allows numbers below $max"
  fi
}

# Submits, or with DRY_RUN=1 only prints what would be submitted. Prints the Slurm job id.
submit() {
  if [[ $DRY_RUN == 1 ]]; then
    echo "DRY_RUN=1, so nothing was submitted. The command would be:" >&2
    printf '  %q' sbatch "$@" >&2
    echo >&2
    echo "DRY-RUN"
    return 0
  fi
  sbatch "$@"
}

# Adds one line to a submissions.txt file, so there is a record of what was submitted and when.
record_submission() {
  local file=$1 jobid=$2 array=$3 extra=$4
  [[ $DRY_RUN == 1 ]] && return 0
  [[ -f $file ]] || echo "# date time slurm_job array commit settings" >"$file"
  echo "$(date '+%Y-%m-%d %H:%M') $jobid $array $(git rev-parse --short HEAD 2>/dev/null || echo unknown) $extra" >>"$file"
}

warn_uncommitted() {
  [[ -n $(git status --porcelain --untracked-files=no 2>/dev/null) ]] &&
    echo "Warning: uncommitted changes, so the commit recorded for this submission will not match exactly what runs" >&2
}

#!/bin/bash

# Slurm version of the starting-configuration part of scripts/run_full_sweep.sh (its "prepare" stage):
#   seeds and structures (here, on the login node: it takes seconds)
#   -> set-up, then untangle, for each id (one single-core task of a Slurm job array per id)
#
# Usage (on the login node, from the repo root, with the python environment active):
#   scripts/slurm/submit_ics.sh
# Settings are environment variables, as in run_full_sweep.sh. Examples:
#   NIDS=10 scripts/slurm/submit_ics.sh
#   ICDIR=ic_N50 NIDS=40 NNUC=50 SETUP_ARGS="-var E 14 -var I 0.2 -var wrapEuniform 20" STAGES=setup scripts/slurm/submit_ics.sh
#
#   NIDS           ids 1 to NIDS                                                10
#   NNUC           nucleosomes, only for structures not made yet                20
#   ICDIR          folder holding initial_positions/ and init_configs/          .  (the repo root)
#                  (the -var icdir of the LAMMPS scripts, e.g. ic_N50)
#   STAGES         "setup untangle", or only "setup", or only "untangle"        "setup untangle"
#                  (untangle only: starts from set-up files that already exist)
#   SETUP_ARGS     extra LAMMPS arguments for setup.lammps                      (empty)
#   UNTANGLE_ARGS  extra LAMMPS arguments for untangle.lammps,                  (empty)
#                  for example UNTANGLE_ARGS="-var nuntangle 50000"
#   RESUME         1 = keep set-up and untangle files that already exist and   0
#                  only do the missing ones (also how to add ids 11 to 20 later)
#   MAX_AT_ONCE    most tasks running at once                                   (settings.sh)
#   DRY_RUN        1 = do everything except submitting, and print the sbatch   0
#                  command instead
# Cluster settings (partition, time limit, LAMMPS path) are in scripts/slurm/settings.sh.
#
# Each task writes the same files as run_full_sweep.sh, into ICDIR/init_configs/:
#   init_config_<id>.init, untangled/init_config_<id>.init, the dumps and LAMMPS logs, and
#   logs/stdout_*_<id>.out. The short Slurm log of each task goes to logs/slurm/id_<id>_<slurm id>.out.
#
# Look at the movies before using the configurations for a sweep, then:
#   scripts/make_sweep.sh -n NAME ... -s init_configs/untangled
#   scripts/slurm/submit_sweep.sh sweeps/NAME
# Or queue the sweep straight away, to start when this array has ended:
#   AFTER=<slurm id printed below> scripts/slurm/submit_sweep.sh sweeps/NAME

if [[ ! -f scripts/slurm/settings.sh || ! -f scripts/lammps/setup.lammps ]]; then
  echo "Error: run this from the repo root" >&2
  exit 1
fi
# shellcheck source=scripts/slurm/settings.sh
source scripts/slurm/settings.sh
# shellcheck source=scripts/slurm/common.sh
source scripts/slurm/common.sh

NIDS=${NIDS:-10}
NNUC=${NNUC:-20}
ICDIR=${ICDIR:-.}
ICDIR=${ICDIR%/}
IC=${ICDIR}/ # prefix for paths, so the default shows as init_configs/... and not ./init_configs/...
[[ $ICDIR == . ]] && IC=""
STAGES=${STAGES:-"setup untangle"}
SETUP_ARGS=${SETUP_ARGS:-}
UNTANGLE_ARGS=${UNTANGLE_ARGS:-}
RESUME=${RESUME:-0}
DRY_RUN=${DRY_RUN:-0}

###############################################
# Checks, before anything is made
###############################################

for v in NIDS NNUC MAX_AT_ONCE; do
  [[ ${!v} =~ ^[1-9][0-9]*$ ]] || fail "$v must be a whole number above 0 (it is '${!v}')"
done
[[ -d $ICDIR ]] || fail "ICDIR folder '$ICDIR' does not exist"
[[ -x $LMP ]] || fail "LAMMPS not found at $LMP (set LMP=... here or in scripts/slurm/settings.sh)"

read -ra stages <<<"$STAGES"
case "${stages[*]}" in
"setup untangle" | setup | untangle) ;;
*) fail "STAGES must be \"setup untangle\", \"setup\" or \"untangle\" (it is '$STAGES')" ;;
esac
do_setup=0
do_untangle=0
[[ " ${stages[*]} " == *" setup "* ]] && do_setup=1
[[ " ${stages[*]} " == *" untangle "* ]] && do_untangle=1

setup_out() { echo "${IC}init_configs/init_config_$1.init"; }
untangle_out() { echo "${IC}init_configs/untangled/init_config_$1.init"; }
# The file the last stage writes: an id that has it is finished
if ((do_untangle)); then final_out() { untangle_out "$1"; }; else final_out() { setup_out "$1"; }; fi

((do_setup)) && [[ ! -d ${IC}initial_positions ]] && fail "no folder ${IC}initial_positions (make it first)"

# Old files may be from before your latest fixes, and the tasks would quietly keep them
if [[ $RESUME != 1 ]]; then
  old=()
  for ((id = 1; id <= NIDS; id++)); do
    ((do_setup)) && [[ -e $(setup_out "$id") ]] && old+=("$(setup_out "$id")")
    ((do_untangle)) && [[ -e $(untangle_out "$id") ]] && old+=("$(untangle_out "$id")")
  done
  if ((${#old[@]} > 0)); then
    echo "Error: files from an earlier run already exist:" >&2
    printf '  %s\n' "${old[@]}" >&2
    echo "They may be older than your latest fixes. Move or delete them, or use RESUME=1 to keep them and only do the missing ids." >&2
    exit 1
  fi
fi

# Ids that still need a task
todo=()
for ((id = 1; id <= NIDS; id++)); do
  [[ -f $(final_out "$id") ]] || todo+=("$id")
done
if ((${#todo[@]} == 0)); then
  say "all $NIDS ids are already done ($(final_out '<id>'))"
  exit 0
fi

if [[ $ICDIR == . ]]; then name=ics; else name=ics_$(basename "$ICDIR"); fi
check_slurm "$name" "${todo[${#todo[@]} - 1]}"

if ((! do_setup)); then
  for id in "${todo[@]}"; do
    [[ -f $(setup_out "$id") ]] || fail "STAGES=untangle starts from $(setup_out "$id"), which does not exist"
  done
fi

echo "Plan"
echo "  git:            $(git rev-parse --abbrev-ref HEAD 2>/dev/null) at $(git rev-parse --short HEAD 2>/dev/null)"
echo "  ids:            $(to_ranges "${todo[@]}") of 1 to $NIDS, in ${IC:-the repo root}"
echo "  stages:         ${stages[*]}"
echo "  set-up args:    ${SETUP_ARGS:-none, script defaults}"
echo "  untangle args:  ${UNTANGLE_ARGS:-none, script defaults}"
echo "  Slurm:          at most $MAX_AT_ONCE at once, ${TIME_IC} each${PARTITION:+, partition $PARTITION}"
warn_uncommitted

###############################################
# Seeds and starting structures (quick, so done here on the login node)
###############################################

echo
say "=== Seeds and starting structures (ids 1 to $NIDS)"

# Python and the builder are only needed if something has to be made
make_needed=0
for ((id = 1; id <= NIDS; id++)); do
  [[ -f seeds/seed_${id}.lammps ]] || make_needed=1
  ((do_setup)) && [[ ! -f ${IC}initial_positions/data_${id}.lammps ]] && make_needed=1
done
if ((make_needed)); then
  python -c "import numpy" 2>/dev/null || fail "numpy not found. Activate the python environment first (conda activate mphys)"
  if ((do_setup)) && [[ ! -x initial_condition_builder/generate_ic ]]; then
    # The compiler warnings are only shown if the build fails
    make -C initial_condition_builder >initial_condition_builder/make.log 2>&1 || {
      grep -i "error" initial_condition_builder/make.log | head -10 >&2
      fail "could not build initial_condition_builder (full output in initial_condition_builder/make.log)"
    }
  fi
fi

# Both scripts keep files that already exist. The seed files are always in seeds/, whatever ICDIR is,
# because that is where the LAMMPS scripts look.
scripts/generate_random_thermal_seeds.sh "$NIDS" | grep -v "already exists"
((do_setup)) && scripts/generate_random_IC.sh "$NIDS" "$NNUC" "$ICDIR" | grep -v "already exists"

data_files=()
for ((id = 1; id <= NIDS; id++)); do
  [[ -f seeds/seed_${id}.lammps ]] || fail "seeds/seed_${id}.lammps was not made"
  # LAMMPS only accepts seeds from 1 to 900,000,000
  awk '$1 == "variable" && ($2 == "seed" || $2 == "seed2") && $3 == "equal" && $4 ~ /^[0-9]+$/ && $4 >= 1 && $4 <= 900000000 {n++} END {exit n != 2}' "seeds/seed_${id}.lammps" ||
    fail "seeds/seed_${id}.lammps should hold a seed and a seed2, each from 1 to 900000000. Delete it and run again"
  if ((do_setup)); then
    f=${IC}initial_positions/data_${id}.lammps
    [[ -f $f ]] || fail "$f was not made (see ${IC}initial_positions/generate_ic_${id}.log)"
    data_files+=("$f")
  fi
done

if ((do_setup)); then
  # The old seed bug made every structure the same, so check they differ
  dupes=$(md5sum "${data_files[@]}" | sort | uniq -w32 -D)
  [[ -z $dupes ]] || fail "some starting structures are identical:
$dupes
Delete the copies and run again to make new ones"

  sizes=$(for f in "${data_files[@]}"; do awk '/ atoms$/ {print $1; exit}' "$f"; done | sort -u)
  [[ $(echo "$sizes" | wc -l) -eq 1 ]] || fail "the starting structures do not all have the same number of atoms: $(echo "$sizes" | tr '\n' ' ')"
  say "$NIDS starting structures, all different, $sizes atoms each"

  # With boundary s s s, LAMMPS drops every atom outside the box in the data file header.
  # This only edits the box lines of a file, and only if needed.
  fitted=$(scripts/fit_box.sh -q "${data_files[@]}")
  fit_rc=$?
  [[ -n $fitted ]] && echo "$fitted"
  ((fit_rc == 0)) || fail "scripts/fit_box.sh could not fix the box of a starting structure (see above)"
  [[ -n $fitted ]] && echo "Only the box lines of the files above changed, not the atom positions. Commit them so the repository matches what was run."
else
  say "$NIDS seed files ready"
fi

###############################################
# Submit set-up and untangle, one task per id
###############################################

echo
say "=== Submitting ${stages[*]} for ids $(to_ranges "${todo[@]}")"

# LAMMPS does not make folders, and Slurm needs the folder for its log before the task starts
logs=${IC}init_configs/logs
mkdir -p "$logs/slurm" "${IC}init_configs/untangled"

array=$(to_ranges "${todo[@]}")
make_slurm_opts "$TIME_IC"
slurm_opts+=(
  --job-name="$name"
  --array="${array}%${MAX_AT_ONCE}"
  --output="$logs/slurm/id_%a_%A.out"
)

jobid=$(submit "${slurm_opts[@]}" scripts/slurm/ic_task.sbatch "$LMP" "$ICDIR" "${stages[*]}" "$SETUP_ARGS" "$UNTANGLE_ARGS") ||
  fail "sbatch failed (see its message above)"
jobid=${jobid%%;*} # --parsable prints "id" or "id;cluster"
[[ $DRY_RUN == 1 ]] && exit 0

# Spaces become + so the record keeps one column per setting
stage_list=${stages[*]}
record_submission "$logs/slurm/submissions.txt" "$jobid" "$array%$MAX_AT_ONCE" \
  "stages=${stage_list// /+} setup_args=${SETUP_ARGS// /+} untangle_args=${UNTANGLE_ARGS// /+}"

if ((do_untangle)); then ready=${IC}init_configs/untangled; else ready=${IC}init_configs; fi
echo
say "submitted ids $array as Slurm job $jobid, at most $MAX_AT_ONCE at once"
echo "  queue:      squeue -u $USER -n $name"
echo "  results:    sacct -j $jobid -X --format=JobID,State,ExitCode,Elapsed,NodeList"
echo "  task logs:  $logs/slurm/"
echo "  cancel:     scancel $jobid"
echo "Finished configurations go to $ready/init_config_<id>.init. If some ids fail, fix the cause and"
echo "run again with RESUME=1 to redo only those."
echo
echo "Check the fibres before a sweep (movie, not just the last frame), for example:"
if ((do_untangle)); then
  echo "  vmd -lammpstrj ${IC}init_configs/untangled/dump_initial_1.nucleosomes -e scripts/vmd/colours.tcl"
else
  echo "  vmd -lammpstrj ${IC}init_configs/dump_initial_1.nucleosomes -e scripts/vmd/colours.tcl"
fi
echo "Or queue a sweep now that starts when this job has ended:"
echo "  scripts/make_sweep.sh -n NAME -E \"...\" -I \"...\" -W \"...\" -r REPS -s $ready"
echo "  AFTER=$jobid scripts/slurm/submit_sweep.sh sweeps/NAME"

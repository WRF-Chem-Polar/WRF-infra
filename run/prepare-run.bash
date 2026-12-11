#!/bin/bash
#
# Copyright (c) 2026 LATMOS (France, UMR 8190) and IGE (France, UMR 5001).
#
# License: BSD 3-clause "new" or "revised" license (BSD-3-Clause).
#
# This script prepares a run directory.
#
# For documentation, run:
#
# ./prepare-run --help
#
# (or look at the variable ${docstring} below).

set -e

docstring=$(cat <<'EOF'
This script prepares a run directory, by copying and pre-processing templates.

Options:

--help
    Prints this docstring and exits without error.

--target
    Path to the directory to be created with all the resources
    for a run. This directory must not already exist.

EOF
)

# ---------------------- #
# Command-line arguments #
# ---------------------- #

dir_work="$(pwd)"
for ((i = 1; i <= $#; i++)); do
    arg="${!i}"
    if [[ "${arg}" == "--help" ]]; then
        echo -e "\n${docstring}\n"
        exit 0
    elif [[ "${arg}" == "--target" && $i < $# ]]; then
        i=$((i+1))
        dir_target="${!i}"
    else
        echo "error: could not parse command-line arguments."
        exit 1
    fi
done

# ------------------------- #
# Prepare the run directory #
# ------------------------- #

if [[ -d "${dir_target}" ]]; then
   echo "Error: target directory (${dir_target}) already exists."
   exit 1
fi
dir_script="$(dirname "$(readlink -f $0)")"
dir_infra=$(dirname "${dir_script}")
source "${dir_infra}/run/commons/commons.bash"
dir_shared=$(get_host_config_value default.locations dir-shared yes)
dir_work=$(get_host_config_value default.locations dir-work yes)
dir_outputs=$(get_host_config_value default.locations dir-outputs yes)
cp -r "${dir_infra}/run/template" "${dir_target}"
sed -i \
    -e "s@<dir_infra>@${dir_infra}@g" \
    -e "s@<dir_shared>@${dir_shared}@g" \
    -e "s@<dir_work>@${dir_work}@g" \
    -e "s@<dir_outputs>@${dir_outputs}@g" \
    "${dir_target}/simulation.conf"

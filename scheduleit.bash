#!/bin/bash
#
# Copyright (c) 2026 LATMOS (France, UMR 8190) and IGE (France, UMR 5001).
#
# License: BSD 3-clause "new" or "revised" license (BSD-3-Clause).
#
# Run a script through the local scheduler.
#

# Get information about the environment
dir_infra="$(dirname "$(readlink -f $0)")"
source "${dir_infra}/run/commons.bash"
host=$(cd "${dir_infra}"; get_host_name)

# Define default values
declare -A scheduler_opts
scheduler_opts[time]="01:00:00"
scheduler_opts[nodes]="1"
scheduler_opts[ntasks-per-node]="1"
if [ ! -z ${WRFINFRA_PROJECTNAME} ]; then
    scheduler_opts[project]="${WRFINFRA_PROJECTNAME}"
fi

# Parse command line arguments
declare -A scheduler_opts_cdm
while [[ $# -gt 0 && $1 == --* ]]; do
    scheduler_opts_cdm["${1#--}"]="$2"
    shift 2
done
script="$1"
shift
script_args=("$@")

# Parse the scheduler options written in the file
while read -r _ key value; do
    scheduler_opts["${key#--}"]="${value}"
done < <(grep -E '^#(SCHEDULER|SBATCH)' "${script}" | sed "s/=/ /g")

# Combine the scheduler options from the two sources
# (command-line arguments have precedence)
for key in "${!scheduler_opts_cdm[@]}"; do
    value="${scheduler_opts_cdm[${key}]}"
    scheduler_opts["${key}"]="${value}"
done

# Special treatment for Python scripts

if [[ ${script} == *.py ]]; then
    source "${dir_infra}/run/commons.bash"
    cmd_python=$(get_host_config_value run.all cmd-python yes)
    [[ -z ${cmd_python} ]] && cmd_python=python
    script="${cmd_python} ${script}"
elif [[ "${host}" == "dahu" ]]; then
    [[ ${script} != */* ]] && script="./${script}"
    script="-S ${script}"
fi

# Define the scheduler command for the host

case ${host} in

    dahu)

        time="${scheduler_opts[time]}"
        nodes="${scheduler_opts[nodes]}"
        ntasks="${scheduler_opts[ntasks-per-node]}"
        args=()
        args+=("--resource")
        args+=("nodes=${nodes}/core=${ntasks},walltime=${time}")
        for key in "${!scheduler_opts[@]}"; do
            case ${key} in
                nodes|time|ntasks-per-node)
                    continue
                    ;;
                mem|partition)
                    ;;
                *)
                    args+=("--${key}" "${scheduler_opts[${key}]}")
                    ;;
            esac
        done
        cmd="/usr/bin/oarsub ${args[*]} ${script} ${script_args}"

        ;;

    jeanzay)

        args=()
        for key in "${!scheduler_opts[@]}"; do
            case ${key} in
                project)
                    args+=("--account" "${scheduler_opts[${key}]}")
                    ;;
                *)
                    args+=("--${key}" "${scheduler_opts[${key}]}")
                    ;;
            esac
        done
        cmd="/usr/bin/sbatch ${args[*]} ${script} ${script_args}"

        ;;

    jed|spirit)

        cmd="/usr/bin/sbatch ${scheduler_opts[*]} ${script} ${script_args}"

        ;;

esac

# Run the command
echo -e "Running the command:\n${cmd}"
# $cmd

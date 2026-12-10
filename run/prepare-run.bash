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
        log "error: could not parse command-line arguments."
        exit 1
    fi
done

# --------- #
# Functions #
# --------- #

function get_git_root_dir {
    # Prints the git root directory of given directory or current location.
    #
    # Parameters
    # ----------
    # path: str
    #     (optional, default=current working directory) The path to the
    #     directory belonging to the git repository of interest.
    #
    # Returns
    # -------
    # int
    #     Zero if git root directory could be found, non-zero otherwise.
    #
    # Notes
    # -----
    # If within a submodule, it gives the path of the super project repository.
    #
    # This implementation uses the git command. If git is not available or if
    # it is too old, we use the fallback get_git_root_dir_nogit instead.
    #
    if [[ $# -eq 0 ]]; then
        local path=$(pwd)
    elif [[ $# -eq 1 ]]; then
        local path=$1
    else
        echo "commons.bash: get_git_root_dir: need 0 or 1 argument." >&2
        return 1
    fi
    if ! which git > /dev/null 2>&1 ; then
        # Use fallback implementation
        get_git_root_dir_nogit "$path"
        return $?
    fi
    local git_version=$(git --version | cut -d" " -f3)
    if awk "BEGIN {exit !(${git_version%.*} < 2.13)}"; then
        # Git v2.13 introduces --show-superproject-working-tree which is used
        # below. We use the fallback implementation if not available
        get_git_root_dir_nogit "$path"
        return $?
    fi
    local git_repo=$(git -C "${path}" rev-parse \
                         --show-superproject-working-tree --show-toplevel)
    if [[ $? -ne 0 ]]; then
        echo "commons.bash: get_git_root_dir: git command failed." >&2
        return 3
    fi
    echo "${git_repo}" | head -n 1
}

function get_git_root_dir_nogit {
    # Same as get_git_root_dir but without using git commands.
    #
    # This implementation is probably not as robust as the one relying on git,
    # so we keep both and we use this one as a fallback if git is absent or
    # too old.
    #
    local name="get_git_root_dir_nogit"
    if [[ $# -eq 0 ]]; then
        local path=$(pwd)
    elif [[ $# -eq 1 ]]; then
        local path=$1
    else
        echo "commons.bash: $name: need 0 or 1 argument." >&2
        return 1
    fi
    if [ ! -d "$path" ]; then
        echo "commons.bash: $name: directory does not exist." >&2
    fi
    path=$(realpath $path)
    while [ true ]; do
        if [ -d "$path/.git" ]; then
            echo $path
            return 0
        elif [ -f "$path/.git" ];then
            if [ $(grep -cE "^gitdir: " "$path/.git") == 0 ]; then
                # This does not look like a submodule
                echo "commons.bash: $name: Unknown .git file." >&2
                return 2
            fi
        elif [ "$path" == "/" ]; then
            echo "commons.bash: $name: could not determine git root path." >&2
            return 3
        fi
        path=$(dirname $path)
    done
    echo "commons.bash: $name: this case should be unreachable." >&2
    return 4
}

# ------------------------- #
# Prepare the run directory #
# ------------------------- #

if [[ -d "${dir_target}" ]]; then
   echo "Error: target directory (${dir_target}) already exists."
   exit 1
fi
dir_script="$(dirname "$(readlink -f $0)")"
dir_infra=$(get_git_root_dir "${dir_script}")
cp -r "${dir_infra}/run/template" "${dir_target}"
sed -i -e "s@<dir_infra>@${dir_infra}@g" "${dir_target}/simulation.conf"

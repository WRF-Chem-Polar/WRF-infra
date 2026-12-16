#!/bin/bash
#
# Copyright (c) 2026 LATMOS (France, UMR 8190) and IGE (France, UMR 5001).
#
# License: BSD 3-clause "new" or "revised" license (BSD-3-Clause).
#
# Merge the daily CESM NetCDF files of one month.
#
# For documentation, run:
#
# ./merge_cesm_monthly.bash --help
#
# (or look at the variable ${docstring} below).

set -u

docstring=$(cat <<'EOF'
This script merges the daily CESM NetCDF files of ONE month into a single
monthly NetCDF file. It is called automatically by download_cesm.bash, but
it can also be run by itself.

If ncrcat is not installed on the host, the script re-runs itself inside
the WRF-Chem-Polar runtime container, if available; that is how it runs on
dahu. The container is expected in the sub-directory containers of the
shared directory defined in the host configuration files. Inside the
container, the raw and output directories must be visible; in practice,
they must be inside the shared directory.

A full calendar month is written to YYYY-MM-CESM.nc. When days are missing,
one file per consecutive group of available days is written instead, eg.
YYYY-MM-CESM-15-31.nc, and the missing days are reported. Daily input
files are never deleted by this script.

The exit status is 0 when the merge succeeded, 1 when a merge failed, and
2 when days were missing.

Options:

--help
    Prints this docstring and exits without error.

--start-date
    First day of the month of interest (format: YYYY-MM-DD).

--end-date
    Last day of the month of interest (format: YYYY-MM-DD). Both dates must
    be in the same calendar month.

--raw-dir
    Directory containing the daily NetCDF files.

--output-dir
    Directory where the monthly NetCDF file is written. It is created if
    needed.
EOF
)

# ---------------------- #
# Command-line arguments #
# ---------------------- #

start_date=""
end_date=""
raw_dir=""
output_dir=""
for ((i = 1; i <= $#; i++)); do
    arg="${!i}"
    if [[ "${arg}" == "--help" ]]; then
        echo -e "\n${docstring}\n"
        exit 0
    elif [[ "${arg}" == "--start-date" ]] && (( i < $# )); then
        i=$((i+1))
        start_date="${!i}"
    elif [[ "${arg}" == "--end-date" ]] && (( i < $# )); then
        i=$((i+1))
        end_date="${!i}"
    elif [[ "${arg}" == "--raw-dir" ]] && (( i < $# )); then
        i=$((i+1))
        raw_dir="${!i}"
    elif [[ "${arg}" == "--output-dir" ]] && (( i < $# )); then
        i=$((i+1))
        output_dir="${!i}"
    else
        echo "error: could not parse command-line arguments." >&2
        exit 1
    fi
done
if [[ -z "${start_date}" || -z "${end_date}" || -z "${raw_dir}" || -z "${output_dir}" ]]; then
    echo "error: --start-date, --end-date, --raw-dir, and --output-dir are all required." >&2
    exit 1
fi

# ------------------------- #
# Set-up and further checks #
# ------------------------- #

month=${start_date:0:7}
prefix="FCnudged_f09.mam.mar27.2000_2021.001.cam.h2"
month_end=$(date -u -d "$month-01 +1 month -1 day" +%F)

if [[ "$month" != "${end_date:0:7}" ]]; then
    echo "ERROR: Merge only one month at a time." >&2
    exit 1
fi
# The ncrcat tool (part of the NCO package) does the actual merging. It is
# not installed on every machine: on dahu, it is only available inside the
# WRF-Chem-Polar runtime container. If ncrcat is missing but the runtime
# container is installed, run this script again inside the container.
if ! command -v ncrcat >/dev/null; then
    # The WRF-Chem-Polar runtime container provides ncrcat on machines
    # that do not install NCO. Its location is derived from the shared
    # directory of the host, defined in the host configuration files.
    dir_infra="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
    source "${dir_infra}/run/commons/commons.bash"
    dir_shared=$(get_host_config_value default.locations dir-shared)
    runtime_container="${dir_shared}/containers/runtime.sif"
    if command -v apptainer >/dev/null && [[ -f "$runtime_container" ]]; then
        # -B binds the shared directory inside the container, and the
        # "@" command activates the project environment inside it. The
        # raw and output directories must be visible inside the
        # container; in practice, they must be inside the shared
        # directory.
        script_path=$(readlink -f "$0")
        exec apptainer exec -B "$dir_shared" "$runtime_container" @ bash "$script_path" "$@"
    fi
    echo "ERROR: ncrcat is not installed." >&2
    exit 1
fi
mkdir -p "$output_dir" || exit 1

incomplete=0
failed=0
files=()
outputs=()

if [[ "$start_date" != "$month-01" || "$end_date" != "$month_end" ]]; then
    echo "ERROR: Requested dates do not cover all of $month." >&2
    incomplete=1
fi

# ------------- #
# Merge the days #
# ------------- #

merge_days() {
    # Write one NetCDF file for a consecutive group of available days.
    #
    # Notes
    # -----
    # - Works on the global variables of this script: the days to merge
    #   are the elements of the array `files`, the first and last days
    #   are `first` and `last`, and the target directory is `output_dir`.
    # - A full calendar month is written to YYYY-MM-CESM.nc. A partial
    #   month is written to YYYY-MM-CESM-DD-DD.nc.
    # - Appends the name of the written file to the array `outputs`, and
    #   sets the flag `failed` if the merge fails.
    [[ ${#files[@]} -eq 0 ]] && return

    if [[ "$first" == "$month-01" && "$last" == "$month_end" ]]; then
        name="$month-CESM.nc"
    else
        name="$month-CESM-${first:8:2}-${last:8:2}.nc"
    fi

    temporary="$output_dir/.$name.tmp.$$"
    echo "Merging $first to $last -> $name"

    merge_succeeded=0
    if [[ ${#files[@]} -eq 1 ]]; then
        # A single day needs no concatenation, only a copy.
        cp "${files[0]}" "$temporary" && merge_succeeded=1
    else
        # ncrcat concatenates the daily files along the time dimension.
        ncrcat -O "${files[@]}" "$temporary" && merge_succeeded=1
    fi

    if [[ "$merge_succeeded" == 1 && -s "$temporary" ]]; then
        mv "$temporary" "$output_dir/$name"
        outputs+=("$name")
    else
        echo "ERROR: merge failed for $name" >&2
        rm -f "$temporary"
        failed=1
    fi
    files=()
}

day="$start_date"
while [[ ! "$day" > "$end_date" ]]; do
    file="$raw_dir/$prefix.$day-21600.nc"

    if [[ -s "$file" ]]; then
        [[ ${#files[@]} -eq 0 ]] && first=$day
        files+=("$file")
        last=$day
    else
        echo "ERROR: Missing daily file for $day" >&2
        incomplete=1
        merge_days
    fi
    day=$(date -u -d "$day +1 day" +%F)
done
merge_days

# Remove obsolete partial outputs after successful merging (eg. on retry).
if (( failed == 0 && ${#outputs[@]} > 0 )); then
    for old in "$output_dir/$month"-CESM-??-??.nc; do
        [[ -f "$old" ]] || continue
        [[ " ${outputs[*]} " == *" ${old##*/} "* ]] || rm -f "$old"
    done
fi

if (( failed )); then exit 1; fi
if (( incomplete )); then exit 2; fi
exit 0

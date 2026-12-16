#!/bin/bash
#
# Copyright (c) 2026 LATMOS (France, UMR 8190) and IGE (France, UMR 5001).
#
# License: BSD 3-clause "new" or "revised" license (BSD-3-Clause).
#
# Download daily CESM files, then merge them into monthly NetCDF files.
#
# For documentation, run:
#
# ./download_cesm.bash --help
#
# (or look at the variable ${docstring} below).

#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --time=24:00:00

set -u

docstring=$(cat <<'EOF'
This script downloads daily CESM files from the NCAR OSDF server and merges
them into monthly NetCDF files. The merging is done by the script
merge_cesm_monthly.bash, which is called automatically once per month; it
can also be run by itself.

The data set covers 2001-01-01 to 2022-12-31. Daily files are about 2.4 GB,
so one month of data needs about 75 GB of disk space.

The script can be run interactively or sent to a scheduler, eg. with sbatch
or oarsub.

Failed downloads are retried by the script itself. If a run is cut short,
eg. by walltime, rerunning the same command resumes where the previous run
stopped: complete months are skipped, days already downloaded are not
downloaded again, and interrupted downloads resume from where they stopped.

On machines where the compute nodes cannot reach the data server, the
downloads are routed through another host connected with SSH. The default
download host is defined by the option download-host of the section [data]
of the host configuration files; on dahu, it is cargo, the GRICAD data
transfer host. With no download host, the files are downloaded directly by
the machine running the script. The download host must mount the same file
systems as the machine running the script, since the downloaded files are
written directly to the output directory. The one-time set-up for a
download host is key-based SSH to it, with its host key in
~/.ssh/known_hosts.

The exit status is 0 when every requested month is complete, and 1 when at
least one month is incomplete or failed.

Options:

--help
    Prints this docstring and exits without error.

--start-date
    First day of the period of interest (format: YYYY-MM-DD). This date is
    included in the period.

--end-date
    Last day of the period of interest (format: YYYY-MM-DD). This date is
    included in the period.

--output-dir
    Directory where the monthly NetCDF files are written. It is created if
    needed. Only one run at a time may use a given output directory.

--download-host
    Host through which the downloads are run with SSH. Default: the value
    of the option download-host of the section [data] of the host
    configuration files, or no download host if it is not defined there.
EOF
)

# ---------------------- #
# Command-line arguments #
# ---------------------- #

start_date=""
end_date=""
output_dir=""
download_host=""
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
    elif [[ "${arg}" == "--output-dir" ]] && (( i < $# )); then
        i=$((i+1))
        output_dir="${!i}"
    elif [[ "${arg}" == "--download-host" ]] && (( i < $# )); then
        i=$((i+1))
        download_host="${!i}"
    else
        echo "error: could not parse command-line arguments." >&2
        exit 1
    fi
done
if [[ -z "${start_date}" || -z "${end_date}" || -z "${output_dir}" ]]; then
    echo "error: --start-date, --end-date, and --output-dir are all required." >&2
    exit 1
fi

# --------------- #
# Check arguments #
# --------------- #

for day in "$start_date" "$end_date"; do
    if [[ $(date -u -d "$day" +%F 2>/dev/null) != "$day" ]]; then
        echo "ERROR: Invalid date: $day (use YYYY-MM-DD)" >&2
        exit 1
    fi
done
if [[ "$start_date" > "$end_date" ]]; then
    echo "ERROR: Start date is after end date." >&2
    exit 1
fi

# ------------------------------ #
# Set-up and further checks #
# ------------------------------ #

raw_dir="$output_dir/.cesm_raw_tmp"

base_url="https://osdf-director.osg-htc.org/ncar/gdex/d313008/hist"
prefix="FCnudged_f09.mam.mar27.2000_2021.001.cam.h2"
merge_script="$(dirname "$(readlink -f "$0")")/merge_cesm_monthly.bash"

# With a download host, wget runs there through SSH; otherwise it runs
# locally. The default comes from the [data] section of the host
# configuration files.
dir_infra="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
# commons.bash expects this variable; its checks apply to simulation.conf,
# which this script does not use.
check_simulation_conf=no
source "${dir_infra}/run/commons/commons.bash"
if [[ -z "$download_host" ]]; then
    download_host=$(get_host_config_value data download-host)
fi

# The merger checks ncrcat by itself.
command -v wget >/dev/null || { echo "ERROR: wget is not installed." >&2; exit 1; }
# Check that the download host is reachable, if any.
if [[ -n "$download_host" ]]; then
    ssh -o BatchMode=yes "$download_host" true \
        || { echo "ERROR: cannot reach $download_host through SSH." >&2; exit 1; }
fi
[[ -f "$merge_script" ]] || { echo "ERROR: Missing $merge_script" >&2; exit 1; }
mkdir -p "$raw_dir" || exit 1

# Refuse to run if another instance is already using the output
# directory. The lock is a directory: creating a directory is atomic,
# even on network file systems where flock is not coherent across
# nodes (eg. BeeGFS). A killed run leaves the lock behind; it must be
# removed by hand before the next run.
lock_dir="$output_dir/.cesm_lock"
if ! mkdir "$lock_dir" 2>/dev/null; then
    echo "ERROR: $output_dir is already in use by another run." >&2
    echo "ERROR: if that is not the case, remove ${lock_dir}." >&2
    exit 1
fi
# Remove the lock on exit. Raw files of incomplete months are kept
# so that a retry can resume them.
trap 'rmdir "$lock_dir"' EXIT

# Stop our leftover wget downloads on the download host, if any. A
# killed job can leave its wget running there: when the job dies, its
# network goes away silently, so the remote sshd never sees the
# disconnect and nothing stops the child. Two writers on the same file
# would corrupt it. The pattern is the raw directory, so downloads of
# other runs are not affected, and only our own processes can be
# signalled anyway.
if [[ -n "$download_host" ]]; then
    ssh -o BatchMode=yes "$download_host" \
        "pkill -f \"wget .*${raw_dir}\" || true"
fi

# --------------- #
# Download a file #
# --------------- #

download_day() {
    # Download a single daily file.
    #
    # Parameters
    # ----------
    # str
    #     The URL of the file to download.
    # str
    #     The name of the target file for the download.
    #
    # Notes
    # -----
    # - On dahu, wget is run on cargo.
    # - IPv4 is forced because the OSDF director resolves to an IPv6
    #   address first, and IPv6 is not routed on all supported machines.
    # - The progress meter prints one dot per megabyte: the log shows
    #   the pace of the download, and a wget left over from a killed
    #   job dies on its next print once the connection is gone.
    local url="$1"
    local part_file="$2"

    if [[ -n "$download_host" ]]; then
        ssh -o BatchMode=yes "$download_host" \
            "wget -4 -c --tries=5 --timeout=60 --progress=dot:mega -O '$part_file' '$url'"
    else
        wget -4 -c --tries=5 --timeout=60 --progress=dot:mega \
            -O "$part_file" "$url"
    fi
}

# -------------- #
# Download months #
# -------------- #

errors=0
current="$start_date"

while [[ ! "$current" > "$end_date" ]]; do
    month=${current:0:7}
    last_day=$(date -u -d "$month-01 +1 month -1 day" +%F)
    [[ "$end_date" < "$last_day" ]] && last_day="$end_date"

    echo "=== $month: $current to $last_day ==="

    # A finished calendar month does not need downloading again.
    if [[ "$current" == "$month-01" &&
          "$last_day" == "$(date -u -d "$month-01 +1 month -1 day" +%F)" &&
          -s "$output_dir/$month-CESM.nc" ]]; then
        echo "Already complete: $month-CESM.nc"
    else
        # Download the days of the month. The NCAR caches fail
        # sporadically, so missing days are retried a few times; wget -c
        # resumes interrupted .part files.
        pass=1
        max_passes=5
        while (( pass <= max_passes )); do
            missing=""
            day="$current"
            while [[ ! "$day" > "$last_day" ]]; do
                filename="$prefix.$day-21600.nc"
                file="$raw_dir/$filename"
                url="$base_url/${day:0:4}/$filename"

                if [[ ! -s "$file" ]]; then
                    echo "Downloading $day"
                    if download_day "$url" "$file.part" && [[ -s "$file.part" ]]; then
                        mv "$file.part" "$file"
                    else
                        echo "ERROR: Could not download $day" >&2
                        missing="$missing $day"
                    fi
                fi
                day=$(date -u -d "$day +1 day" +%F)
            done

            # Stop as soon as every day of the month is on disk.
            [[ -z "$missing" ]] && break
            # Give up on the last pass and let the merger write the
            # partial output; otherwise wait a bit and try again.
            (( pass == max_passes )) && break
            echo "Retrying failed days of $month (pass $((pass + 1)) of $max_passes):$missing"
            sleep 60
            pass=$((pass + 1))
        done

        # Missing days are handled by the merger (partial files + an error).
        if bash "$merge_script" \
            --start-date "$current" \
            --end-date "$last_day" \
            --raw-dir "$raw_dir" \
            --output-dir "$output_dir"; then
            # Delete raw files only if the entire calendar month succeeded.
            day="$current"
            while [[ ! "$day" > "$last_day" ]]; do
                rm -f "$raw_dir/$prefix.$day-21600.nc"
                day=$(date -u -d "$day +1 day" +%F)
            done
        else
            errors=1
            echo "ERROR: $month incomplete or merge failed; raw files kept." >&2
        fi
    fi
    current=$(date -u -d "$last_day +1 day" +%F)
done

rmdir "$raw_dir" 2>/dev/null || true
echo "Finished. Output directory: $output_dir"
exit "$errors"

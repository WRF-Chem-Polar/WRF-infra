This directory contains the definitions of environments for compiling and running WPS and WRF/WRF-Chem on different machines.

There is one file per supported machine. This file should be named `$host.config` (the value of `$host` is determined by the mapping defined in the `hosts` file).

This file should follow the syntax of "config files" (also known as "INI files"). The reference for this syntax is Python's `configparser` module.

What follows describes the typical content of these configuration files.

# Section "default.locations"

This section contains default locations on the host. These are written to `simulation.conf` when preparing a run with `run/prepare-run.bash`. Note that at run-time, run scripts use values written in `simulation.conf`, not the values written in this section.

 - `dir-shared`: path to the directory containing shared resources (WRF installs, input data, etc.).

 - `dir-work`: path to the working directory ie. the directory where temporary files will be written and where all the calculations will be performed. In HPC centers, this is typically, although not necessarily, somewhere on the scratch.

 - `dir-outputs`: path to the directory where the simulation's outputs will be written (subdirectories will be created inside that directory for each part of the workflow).

# Section "common"

This section is mandatory only if a scheduler is used. It defines parameters that are common to everything (compiling and running WPS and WRF).

 - `job-exe` (mandatory for scheduler use): the executable of the scheduler.

 - `job-exe-option-$n` (optional): command line options for the scheduler. To specify multiple options, use this parameter multiple times with n=1, 2, ...

 - `job-header-prefix` (mandatory for scheduler use): the prefix of the scheduler instruction lines in job scripts (eg. `#SBATCH --` if scheduler uses lines such as `#SBATCH --time=00:01:00`).

 - `job-header-separator` (mandatory for scheduler use): the character string that separates option names from option values in scheduler instruction lines in job scripts (typically an equal sign or a space character).

 - `job_header_option_${option_name}` (optional): the value of given scheduler option.

 - `shell` (optional): Bash commands to be executed before compiling and executing WPS or WRF.

 - `job-header-need-project-option` (optional, default=false): whether the host's scheduler requires a project name. Accepted values are `true`and `false` (case insensitive).

 - `job-header-project-option-name` (optional): the name of the "project" option in the scheduler. Ignored if `job-header-need-project-option` is false.

# Section "compile.all"

This section is optional and defines parameters that are common to the compilation of WRF and WPS.

 - `job_header_option_${option_name}` (optional): the value of given scheduler option, has precedence over the one in section "common".

 - `shell` (optional): Bash commands to be executed before compiling WRF and WPS.

# Section "compile.WRF"

This section is mandatory when compiling WRF and defines parameters that are specific to the compilation of WRF.

 - `job_header_option_${option_name}` (optional): the value of given scheduler option, has precedence over the one in section "compile.all".

 - `shell` (optional): contains Bash commands to be executed before compiling WRF.

 - `configure-opt` (mandatory): the option which defines the host platform and compiler suite to use for WRF/WRF-Chem, to choose from the list when running the vanilla WRF configure script.

Note that when compiling WRF, the `shell` commands of the "common" section will be executed before the `shell` commands of the `compile.all` section, which will themselves be executed before the `shell` commands of the "compile.WRF" section.

# Section "compile.WPS"

Same as "compile.WRF" but for compiling WPS.

# Section "run.all"

This section is mandatory when running WPS, real, or WRF.

 - `cmd-mpirun` (mandatory): the wrapper command to start MPI-enabled programs.

 - `cmd-python` (mandatory): the command to execute Python.

# Section "data"

This section is optional and defines parameters for the data download and pre-processing scripts of the `data/` directory.

 - `download-host` (optional): name of a host, reachable through SSH, through which data downloads are run on machines that cannot download data directly, eg. because the compute nodes block the necessary network traffic. The download host must mount the same file systems as the machine running the download. Machines that do not define this option download data directly.

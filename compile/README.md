# Running the WRF installation script

To install WRF, run:

```sh
python compile_WRF.py
```

This script is a wrapper around WRF's existing configuration and installation scripts (`configure` and `compile`, respectively).

It accepts a number of command-line options. For example:

```sh
python compile_WRF.py --commit=polar/v4.3.3 --destination=~/WRF-install
```

Use:

```sh
python compile_WRF.py --help
```

for a quick summary of all installation options. See sections below for a more detailed description.

Options can also be specified in a JSON input file, using the command-line argument `--optfile`, for example:

```sh
python compile_WRF.py --optfile=~/work/my-WRF-config.json
```

See below for an example of such a JSON file.

> [!IMPORTANT]
> When an option is given both as a command-line argument and in the JSON file, the command-line argument takes precedence.

> [!NOTE]
> `compile_WRF.py` creates and runs a compilation script (`compile.job`) in the cloned repository. It also creates a file (`compile.json`) that lists the compilation options.

# Running the WPS installation script

The WPS installation script works in a very similar way as the WRF installation script.

One option that you will most likely have to use is `--wrfdir`, which specifies where WRF is installed (WPS must be compiled after WRF), for example:

```sh
python compile_WPS.py --wrfdir=/path/to/installation/of/WRF
```

# Description of the options

> [!TIP]
> The example JSON files given in the next section lists the default values.

> [!NOTE]
> Boolean options (such as `scheduler` and `dry`) can be specified as "yes", "y", "true", "t" (similarly for negative values). The values are not case-sensitive.

## Options common to WRF and WPS

 - `optfile`: the path to a file containing the compilation options, in the JSON format. See below for an example of such a file. This option has no default value.

 - `repository`: the address of the WRF repository to clone from.

 - `commit`: the reference to the specific commit to use. It can be the hash (shortened or not) of the commit, a tag, or the name of the branch, in which case the last commit of the branch will be used (this is conveninent for testing purposes but it is **not** reproducible because the last commit of a branch can change with time).

 - `destination`: the path to where WRF should be cloned and installed.

 - `git`: the git command to use. This can be useful to use a custom git installation.

 - `scheduler`: whether to use the system's scheduler (eg. slurm on Spirit) to do the compilation.

 - `patches`: the path to the directory containing patches. For example, if you want to patch the file `chem/chem_driver.F` before compilation, create a directory containing the patch (eg. `~/my-patches/chem/chem_driver.F.patch`), and use this option as `--patches=~/my-patches`. This option has no default value.

 - `sources`: the path to the directory containing additional source files. These files will be copied to the WRF repository before compilation. For example, if you want to replace the file `chem/chem_driver.F` before compilation, create a directory containing your version of this file (eg. `~/custom-src/chem/chem_driver.F.patch`) and use this option as `--sources=~/custom-src`. This option has no default value.

 - `dry`: whether this is a dry run or not. In a dry run, this script does everything except actually running the compile script. The default value is `False`.

 - `scheduler-opt`: this option takes two values and is used to pass additional options and their values to the scheduler (for example: `--scheduler-opt project myproject`). Can be specified multiple times.

## Options specific to WRF

 - `executable`: the name of the WRF executable to compile (note that the main WRF model executable is called `em_real`).

 - `components`: a comma-separated list of extra WRF components to compile. These are used, for example, to (de)activate the compilation of WRF-Chem. See the file `configure` in the WRF repository for a list of available components.

## Options specific to WPS

 - `wrfdir`: the directory where WRF is installed.

# Default values in JSON format

## WRF

```json
{
    "repository": "https://github.com/Regional-Modeling-LATMOS-IGE/WRF-Chem-Polar.git",
    "commit": "polar/main",
    "destination": "./WRF",
    "git": "git",
    "scheduler": "yes",
    "executable": "em_real",
    "components": "kpp,chem"
}
```

## WPS

```json
{
    "repository": "https://github.com/wrf-model/WPS.git",
    "commit": "master",
    "destination": "./WPS",
    "git": "git",
    "scheduler": "yes",
    "patches": "compile/patches_WPS directory of this repository",
    "wrfdir": "./WRF",
}
```

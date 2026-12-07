#!/bin/bash
#
# Copyright (c) 2025-2026 LATMOS (France, UMR 8190) and IGE (France, UMR 5001).
#
# License: BSD 3-clause "new" or "revised" license (BSD-3-Clause).
#
# This script configures and runs real.exe and the associated pre-processors.
#

#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --time=06:00:00
#SBATCH --partition=zen16
#SBATCH --mem=6G

#-------------#
# Preparation #
#-------------#

# We stop execution of the script as soon as a command fails
set -e

# Load simulation parameters and common resources
source ../simulation.conf
[[ -f ${dir_infra}/run/commons/header.txt ]] && cat ${dir_infra}/run/commons/header.txt
check_simulation_conf=yes
source ${dir_infra}/run/commons/commons.bash

submit_dir=$(pwd)

#-------------#
# Environment #
#-------------#

eval "$(get_host_config_value common shell)"
eval "$(get_host_config_value run.all shell)"
eval "$(get_host_config_value run.real shell)"
cmd_python=$(get_host_config_value run.all cmd-python yes)
cmd_mpirun=$(get_host_config_value run.all cmd-mpirun yes)

# Add WRF-Chem preprocessors to PATH
PATH=/proju/wrf-chem/software/wrf-installs/WRF-Chem-Preprocessing-Tools/bin:$PATH

#------------------------------------#
# Prepare REAL files and directories #
#------------------------------------#

WPSDIR="$dir_outputs/wps.${runid_wps}.$(utc -d ${date_start} +%Y-%m-%dZ)"

# Directory containing real.exe output (e.g. wrfinput_d01, wrfbdy_d01 files)
REALDIR="$dir_outputs/real.${runid_wps}.${runid_real}.$(utc -d ${date_start} +%Y-%m-%dZ)"
if [ -d "$REALDIR" ]; then
  rm -f "$REALDIR/"*
else
  mkdir -pv "$REALDIR"
fi

# Also create a temporary work directory
SCRATCH="$dir_work/real.${runid_wps}.${runid_real}.$(utc -d ${date_start} +%Y-%m-%dZ).${SLURM_JOBID}"
rm -rf "$SCRATCH"
mkdir -pv "$SCRATCH"
cd "$SCRATCH" || exit

# Write the info on input/output directories to run log file
echo " "
echo "-------- $SLURM_JOB_NAME: Launch real.exe and preprocessors --------"
echo "Running from ${date_start} to ${date_end}"
echo "Running version real.exe from $dir_wrf"
echo "Running on scratchdir $SCRATCH"
echo "Writing output to $REALDIR"
echo "Input files from WPS taken from $WPSDIR"

# Save this slurm script to the output directory
cp $0 $REALDIR/jobscript_real.sh

cd $SCRATCH

#---- Copy all needed files to scrach space
# Input files from run setup directory
cp $submit_dir/* $SCRATCH/
# Copy executables and WRF auxiliary files to work directory
cp $dir_wrf/run/* $SCRATCH/
# met_em WPS files from WPSDIR
cp ${WPSDIR}/met_em.d* $SCRATCH/

#---- Init spectral nudging parameters
# We only nudge over the scale $nudging_scale in meters
nudging_scale=1000000

# Get values from namelist
cp $submit_dir/../../pymodules/wrfinfra/namelist.py "$SCRATCH/"
wrf_dx=$($cmd_python -u \
           namelist.py \
           --namelist namelist.input \
           --read "domains/dx-0"
)
wrf_dy=$($cmd_python -u \
           namelist.py \
           --namelist namelist.input \
           --read "domains/dy-0"
)
wrf_e_we=$($cmd_python -u \
           namelist.py \
           --namelist namelist.input \
           --read "domains/e_we-0"
)
wrf_e_sn=$($cmd_python -u \
           namelist.py \
           --namelist namelist.input \
           --read "domains/e_sn-0"
)

xwavenum=$(( (wrf_dx * wrf_e_we) / nudging_scale))
ywavenum=$(( (wrf_dy * wrf_e_sn) / nudging_scale))

#-----------------------------------------#
# Run real.exe without biogenic emissions #
#-----------------------------------------#

echo " "
echo "-------- $SLURM_JOB_NAME: run real.exe without bio emissions--------"
echo " "
# Prepare the real.exe namelist, set up run start and end dates
cp -vf $submit_dir/$namelist_real namelist.input
sed -i \
    -e "s/<start_year>/$(utc -d ${date_start} +%Y)/g" \
    -e "s/<start_month>/$(utc -d ${date_start} +%m)/g" \
    -e "s/<start_day>/$(utc -d ${date_start} +%d)/g" \
    -e "s/<start_hour>/$(utc -d ${date_start} +%H)/g" \
    -e "s/<end_year>/$(utc -d ${date_end} +%Y)/g" \
    -e "s/<end_month>/$(utc -d ${date_end} +%m)/g" \
    -e "s/<end_day>/$(utc -d ${date_end} +%d)/g" \
    -e "s/<end_hour>/$(utc -d ${date_end} +%H)/g" \
    -e "s/<bio_emiss_opt>/0/g" \
    -e "s/<xwavenum>/${xwavenum}/g" \
    -e "s/<ywavenum>/${ywavenum}/g"\
    namelist.input
${cmd_mpirun} ./real.exe
# Check the end of the log file in case real crashes
tail -n20 rsl.error.0000

#---------------------#
# Run megan_bio_emiss #
#---------------------#

# This step creates a wrfbiochemi_* file

echo " "
echo "-------- $SLURM_JOB_NAME: run megan_bio_emiss --------"
echo " "
# megan_bio_emiss often SIGSEGVs at the end but this is not an issue
MEGANEMIS_DIR="$dir_shared_data/natural_emissions/terrestrial/megan"
ln -s "${MEGANEMIS_DIR}/"*".nc" .
sed -i "s:MEGANEMIS_DIR:${MEGANEMIS_DIR}:g" megan_bioemiss.inp
sed -i "s:WRFRUNDIR:$PWD/:g" megan_bioemiss.inp
set +e # Temporary until we fix the seg fault in megan_bio_emiss
megan_bio_emiss < megan_bioemiss.inp > megan_bioemiss.out
set -e # Temporary until we fix the seg fault in megan_bio_emiss
tail megan_bioemiss.out

#-----------------------------------------#
# Re-run real.exe with biogenic emissions #
#-----------------------------------------#

echo " "
echo "-------- $SLURM_JOB_NAME: run real.exe with bio emissions --------"
echo " "
# Prepare the real.exe namelist, set up run start and end dates
sed -i \
    "s/[ \t]*bio_emiss_opt[ \t]*=.*/bio_emiss_opt = 3, 3, 3,/g" \
    namelist.input
${cmd_mpirun} ./real.exe
# Check the end of the log file in case real crashes
tail -n20 rsl.error.0000

#-----------#
# Run mozbc #
#-----------#

# (use initial and boundary conditions for chemistry +
# aerosols from a MOZART global run, updates the chemistry and aerosol fields
# in wrfinput* and wrfbdy* files)
echo " "
echo "-------- $SLURM_JOB_NAME: run mozbc --------"
echo " "
# Find the boundary condition file autmatically in MOZBC_DIR, assuming it is called e.g. cesm-201202.nc
MOZBC_DIR="$dir_shared_data/chem_boundary/cesm/"
MOZBC_FILE="$(ls -1 --color=never "$MOZBC_DIR/cesm-$(utc -d ${date_start} +%Y%m)"*".nc" | xargs -n 1 basename | tail -n1)"
echo "Run MOZBC for $MOZBC_DIR/$MOZBC_FILE"
if [ -f "$MOZBC_DIR/$MOZBC_FILE" ]; then
  sed -i "s:dir_moz =.*:dir_moz = \'$MOZBC_DIR\':g" cesmbc_mozartmosaic4bin.inp
  sed -i "s/fn_moz  =.*/fn_moz  = \'$MOZBC_FILE\'/g" cesmbc_mozartmosaic4bin.inp
  sed -i "s:WRFRUNDIR:$PWD/:g" cesmbc_mozartmosaic4bin.inp
  mozbc < cesmbc_mozartmosaic4bin.inp > mozbc.out
else
  echo "Error: could not find mozbc file"
  exit 1
fi
tail mozbc.out

#----------------------------#
# Run wesely and exo_coldens #
#----------------------------#

# (needed only for the MOZART gas phase mechanism, creates a
# wrf_season* and exo_coldens* file, containing seasonal dry deposition
# coefficients and trace gases above the domain top, respectively)
echo " "
echo "-------- $SLURM_JOB_NAME: run wesely and exo_coldens --------"
echo " "
sed -i "s:WRFRUNDIR:$PWD/:g" wesely.inp
sed -i "s:WRFRUNDIR:$PWD/:g" exo_coldens.inp
cp $dir_shared_data/dry_deposition/*.nc $SCRATCH
wesely < wesely.inp >  wesely.out
tail wesely.out
cp $dir_shared_data/photolysis/*.nc $SCRATCH
exo_coldens < exo_coldens.inp > exo_coldens.out
tail exo_coldens.out
# Bug fix, XLONG can sometimes be empty in exo_coldens_dXX
ncks -x -v XLONG,XLAT exo_coldens_d01 -O exo_coldens_d01
ncks -A -v XLONG,XLAT wrfinput_d01 exo_coldens_d01

#---------------#
# Run fire_emis #
#---------------#

# This steps creates fire emission files (wrffirechemi*)

echo " "
echo "-------- $SLURM_JOB_NAME: run fire_emis --------"
echo " "
# Find the fire emission file autmatically in FIREEMIS_DIR, assuming it is called e.g. GLOBAL_FINNv1.5_2012.MOZ.txt
#TODO update to latest version
FIREEMIS_DIR="$dir_shared_data/fire_emissions/finn/version1/"
FIREEMIS_FILE="$(ls -1 --color=never "$FIREEMIS_DIR/"*"v1.5"*"_$(utc -d ${date_start} +%Y)"*"MOZ"*".txt" | xargs -n 1 basename | tail -n1)"
echo "Run FIREEMIS for $FIREEMIS_DIR/$FIREEMIS_FILE"
if [ -f "$FIREEMIS_DIR/$FIREEMIS_FILE" ]; then
  sed -i "s:fire_directory    = .*:fire_directory    = \'$FIREEMIS_DIR\',:g" fire_emis_mozartmosaic.inp
  sed -i "s:fire_filename(1)  = .*:fire_filename(1)  = \'$FIREEMIS_FILE\',:g" fire_emis_mozartmosaic.inp
  sed -i "s:wrf_directory     = .*:wrf_directory     = \'$PWD/\',:g" fire_emis_mozartmosaic.inp
  sed -i "s:start_date        = .*:start_date        = \'$(utc -d ${date_start} +%Y-%m-%d)\',:g" fire_emis_mozartmosaic.inp
  sed -i "s:end_date          = .*:end_date          = \'$(utc -d ${date_end} +%Y-%m-%d)\',:g" fire_emis_mozartmosaic.inp
  fire_emis < fire_emis_mozartmosaic.inp > fire_emis.out
else
  echo "Error: could not find fire emis file"
  exit 1
fi
tail fire_emis.out

#---------------------#
# Run cams2wrfchem.py #
#---------------------#

# This step creates wrfchemi* files

echo " "
echo "-------- $SLURM_JOB_NAME: run emission script --------"
echo " "
ANTHRO_EMS_DIR="$dir_shared_data/anthro_emissions/cams/"
cp "${dir_infra}/run/commons/real/cams2wrfchem.py" $SCRATCH/
${cmd_python} -u \
              cams2wrfchem.py \
              --start $(utc -d ${date_start} +%Y-%m-%d) \
              --end $(utc -d ${date_end} +%Y-%m-%d) \
              --domain 1 \
              --dir-em-in ${ANTHRO_EMS_DIR} \
              --CAMS-version ${cams_anthropo_emis_version}

#----------------------------#
# Initialize snow on sea ice #
#----------------------------#

echo " "
echo "-------- $SLURM_JOB_NAME: Initialize snow on sea ice --------"
echo " "
month_start=$(utc -d ${date_start} +%m)
# Only in winter and early spring (December-April)
if ((month_start < 5 || month_start > 11)); then
# Initialize snow depth on sea ice to 30 cm
  ncap2 -s 'where(SEAICE>0. && XLAT>65.) SNOWH=0.3;' wrfinput_d01 -O wrfinput_d01
# Initialize snow water equivalent to 60 kg/m2 (assuming a snow density of 200 kg/m3)
  ncap2 -s 'where(SEAICE>0. && XLAT>65.) SNOW=0.3*200.;' wrfinput_d01 -O wrfinput_d01
# Initialize snow cover to 1
  ncap2 -s 'where(SEAICE>0. && XLAT>65.) SNOWC=1.;' wrfinput_d01 -O wrfinput_d01
fi

#--------------------------------------#
# Erodability pre-processor for HLdust #
#--------------------------------------#
echo " "
echo "-------- $SLURM_JOB_NAME: Use high-latitude erodibility data --------"
echo " "
${cmd_python} hldust_regrid_wrfinput_erod.py ./wrfinput_d01

#----------#
# Finalize #
#----------#

echo " "
echo "-------- $SLURM_JOB_NAME: transfer real.exe output --------"
echo " "

rm -f ./met_em*
cp ./*.inp ./*.out ./rsl* "$REALDIR/"
cp ./*d0* "$REALDIR/"
cp ./namelist.input "$REALDIR/namelist.input.real"
cp ./namelist.output "$REALDIR/"
rm -rf "$SCRATCH"
echo "Successful execution of script $0"

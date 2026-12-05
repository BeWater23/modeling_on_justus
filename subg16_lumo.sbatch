#!/bin/bash
#
## usage for serial jobs: for com_file in *.com; do sbatch subg16.sbatch "$com_file"; done
# SBATCH/SLURM example for submitting
#     a serial or shared-memory parallel Gaussian job
# on bwForCluster JUSTUS 2 in Ulm
#
# Version 8.1 2022-06-24
#
# PLEASE ...
# * ensure that '%NProcShared=4' (Gaussian) and 'ntasks-per-node=4' (SBATCH) are in sync
# * make sure that 'mem=6gb' (SBATCH) is 2gb larger than '%Mem=4gb' (Gaussian)
# * do not use more than one node since Gaussian is shared-memory parallel only
# * calculate only below $SCRATCH (therefore set $GAUSS_SCRDIR accordingly)
# * copy back only really required result files to save disk space
# * compress files *before* copying them back to the submit dir $SLURM_SUBMIT_DIR
# * copy results back with 'cp' or 'tar+gz' to $SLURM_SUBMIT_DIR (NOT with 'scp')
# * do NOT request more resources than required
# * see cluster documentation for disk space, memory, nodes, queues, runtimes:
#     https://wiki.bwhpc.de/e/Main_Page => JUSTUS 2
#
########## BEGIN QUEUEING SYSTEM JOB PARAMETERS:
#
# # Put '#SBATCH' in front of a line to pass the option to the 'sbatch' command.
# # Keep the comment character '#' without 'SBATCH' to deactivate the option.
# # See 'man sbatch' for available options and their documentation.
# # Do *NOT* add lines without leading comment character '#'. The section with
# # queueing system instructions ends with the first line without leading '#'.
#
##### JOBNAME SPECIFICATION:
#
# # Name of job in queue: Must start with [a-zA-Z] - max 30 chars [a-zA-Z0-9_.-]
# # Default job name is the name of the submit script (this file).
#
#       --job-name=first_example_job
#
##### STDOUT/STDERR OUTPUT OF JOB:
#
# # %x will be replaced by job name, %j by job id
#
#SBATCH --output=%x.%j.out
#SBATCH --error=%x.%j.out
#
##### E-MAIL SPECIFICATION:
#
# # No emails are send by default. Replace LINUX_USER_NAME with your user name.
#
#       --mail-type=BEGIN,END,FAIL
#       --mail-user=st_ac143876
#
##### QUEUE SPECIFICATION:
#
# # NOT REQUIRED ON JUSTUS 2 - automatically derived from other job parameters.
#
##### PARALLEL EXECUTION:
#
# # Only shared memory parallel (single node 'nodes=1') jobs are supported.
# # Number of cores (workers) per node 'ntasks-per-node' may be between 1 and 48.
# # Several jobs can run on one node. So submitting 4 jobs with 'ntasks-per-node=4' is fine.
# # Keep SBATCH value 'ntasks-per-node' and Gaussian input file value '%NProcShared' in sync.
# #   i.e. if ntasks-per-node is 4 'ntasks-per-node=4', then '%NProcShared=4' must be 4 as well.
# # DON'T WASTE CORES: Doubeling the number of cores per job must reduce
# #                    the jobs run time by at least factor 1.8, better 1.9.
# # For possible values of nodes, cores, run times and available queues see
# #     https://wiki.bwhpc.de/e/Main_Page => JUSTUS 2 => Hardware/Queues
# # Advice: Start with 4 or 8 cores if job run time fits into limits of queues.
#
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=24
#
##### HEAP MEMORY SPECIFICATION:
#
# # Total required main memory per job ('--mem=') of all workers (cores) added together.
# # Keep memory specification of queueing system and Gaussian in sync:
# # Always specify 2GB more in queueing system than in Gaussian input file, i.e.
# # if '%Mem=8gb' is in Gaussian input file, then specify 'mem=10G' in Slurm.
# # The real memory consumption depends on nb. of workers and many other params.
#
#SBATCH --mem=64G
#
##### STACK MEMORY SPECIFICATION:
#
# # Typically Gaussian requires between 100MB and 1000MB of stack memory per worker.
# # A stack limit of 200MB per worker seems to be suitable for most Gaussian jobs.
# # Usually there is no need to change the default value of 200M (see script below).
#
# # For stack memory specification see 'ulimit -s' command below in this script.
#
##### DISK SPACE SPECIFICATION:
#
# # Make sure that "$GAUSS_SCRDIR" points to some directory below "$SCRATCH". 
# # So *NEVER* calculate on any global file system like HOME.
# #
# # Small jobs (all files fit into RAM-DISK: i.e. DISK<90GB + MEM<90GB):
# #   => do not request any node-local SSD disk space (in this case the job
# #      will either use the RAM-DISK or local SSDs depending on the node type)
# #
# # Large jobs (files do not fit into RAM-DISK - typically > 90GB DISK space):
# #   => request node-local disk space via '--gres=scratch:XX' option,
# #      e.g. specify '--gres=scratch:800' for 800 GB
# #      of node-local SSD/NVMe disk space per node:
#
#       --gres=scratch:800
#
# # For possible node-local disk sizes see node properties of the cluster:
# #     https://wiki.bwhpc.de/e/Main_Page => JUSTUS 2 => Hardware/Queues
#
##### JOB RUN TIME SPECIFICATION:
#
# # Job run time specified by time of real clock at wall (1:00:00 = 1 hour).
#
#SBATCH --time=24:00:00
#
########## END QUEUEING SYSTEM JOB PARAMETERS.

# --- Input file handling ---
if [ -z "$1" ]; then
    echo "Usage: sbatch subg16.sbatch your_input.com"
    exit 1
fi

INPUT_FILE="$1"
LOG_FILE="${INPUT_FILE%.com}.log"

echo " "
echo "### Setting up shell environment and defaults for environment vars ..."
echo " "
# Reset all language and locale dependencies (write floats with a dot "."):
unset LANG; export LC_ALL="C"
# Disable all external multi-threading => %NProcShared of g16 is in control
export MKL_NUM_THREADS=1; export OMP_NUM_THREADS=1
# Define fallbacks and "sanitize" important environment variables:
export USER="${USER:=`logname`}"
export SLURM_JOB_ID="${SLURM_JOB_ID:=`date +%s`}"
export SLURM_SUBMIT_DIR="${SLURM_SUBMIT_DIR:=`pwd`}"
export SLURM_JOB_NAME="${SLURM_JOB_NAME:=`basename "$0"`}"
export SLURM_JOB_NAME="${SLURM_JOB_NAME//[^a-zA-Z0-9._-]/_}"
export SLURM_JOB_NUM_NODES="${SLURM_JOB_NUM_NODES:=1}"
export SLURM_CPUS_ON_NODE="${SLURM_CPUS_ON_NODE:=1}"
export SLURM_NTASKS="${SLURM_NTASKS:=1}"
# Increase stack limit to 200M per worker (10M system default not sufficient):
ulimit -s 200000



echo " "
echo "### Printing basic job infos to stdout ..."
echo " "
echo "START_TIME             = `date +'%y-%m-%d %H:%M:%S %s'`"
echo "HOSTNAME               = ${HOSTNAME}"
echo "USER                   = ${USER}"
echo "SLURM_JOB_NAME         = ${SLURM_JOB_NAME}"
echo "SLURM_JOB_ID           = ${SLURM_JOB_ID}"
echo "SLURM_SUBMIT_DIR       = ${SLURM_SUBMIT_DIR}"
echo "SLURM_JOB_NUM_NODES    = ${SLURM_JOB_NUM_NODES}"
echo "SLURM_CPUS_ON_NODE     = ${SLURM_CPUS_ON_NODE}"
echo "SLURM_NTASKS           = ${SLURM_NTASKS}"
echo "SLURM_JOB_NODELIST     = ${SLURM_JOB_NODELIST}"
echo "---------------- ulimit -a -S ----------------"
ulimit -a -S
echo "---------------- ulimit -a -H ----------------"
ulimit -a -H
echo "----------------------------------------------"



echo " "
echo "### Creating TMP_WORK_DIR directory and changing to it ..."
echo " "
# Using "${SCRATCH}" is recommended since Gaussian jobs can create a lot of disk IO:
# NEVER EVER calculate in your home directory.
if test -n "${SCRATCH}" -a -e "${SCRATCH}" -a -d "${SCRATCH}" -a "${SCRATCH}" != "/scratch" -a "${SCRATCH}" != "/tmp" -a "${SCRATCH}" != "/ramdisk"; then
  TMP_BASE_DIR="${SCRATCH:=/tmp/${USER}}"
else
  TMP_BASE_DIR="${TMPDIR:=/tmp/${USER}}"
fi
JOB_WORK_DIR="${SLURM_JOB_NAME}.${SLURM_JOB_ID%%.*}.$(date +%y%m%d_%H%M%S)"
TMP_WORK_DIR="${TMP_BASE_DIR}/${JOB_WORK_DIR}"
echo "TMP_BASE_DIR           = ${TMP_BASE_DIR}"
echo "JOB_WORK_DIR           = ${JOB_WORK_DIR}"
echo "TMP_WORK_DIR           = ${TMP_WORK_DIR}"
mkdir -vp "${TMP_WORK_DIR}"
cd "${TMP_WORK_DIR}"
#cp -v "$0" "${TMP_WORK_DIR}/"



echo " "
echo "### Loading software module:"
echo " "
module unload chem/gaussian
module load chem/gaussian/g16.C.01
if test -z "$GAUSSIAN_VERSION"; then
  echo "ERROR: Failed to load module 'chem/gaussian/g16.C.01'."
  exit 101
fi
echo "GAUSSIAN_VERSION       = $GAUSSIAN_VERSION"
module load chem/nbo/7.0.10_i8                                    #mandatory to run the nbo analysis
module list

export GAUSS_SCRDIR="${TMP_WORK_DIR}"
echo "GAUSS_SCRDIR           = $GAUSS_SCRDIR"



echo " "
echo "### Copying input files to TMP_WORK_DIR:"
echo " "

cp -v  "${SLURM_SUBMIT_DIR}/${INPUT_FILE}" "${TMP_WORK_DIR}/"



echo " "
echo "### Running application ..."
echo " "
time g16 < "$INPUT_FILE" > "$LOG_FILE" 2>&1

exit_code=$?
echo ""
echo "Executable finished with exit code $exit_code"

# Generate orbital files only after successful completion.
if [[ "$exit_code" -eq 0 ]] &&
   tail -n 10 "$LOG_FILE" | grep -q "Normal termination"; then

    # Your current inputs use matching names:
    # DP0110_LUMO.com -> DP0110_LUMO.chk
    stem=$(basename "${INPUT_FILE%.*}")

    echo "### Creating formatted checkpoint ..."
    if formchk "${stem}.chk" "${stem}.fchk"; then
        echo "### Creating LUMO cube ..."
        cubegen 0 MO=LUMO "${stem}.fchk" "${stem}.cube" -3 h
    fi
else
    echo "Gaussian failed; skipping orbital generation."
fi

# Remarks:
#
# ********** IMPORTANT PLEASE CHECK FOR EVERY NEW JOB TYPE **********
#
# Please make sure, that the memory and core specifications are
# consistent in the queueing system script and the Gaussian command/input file:
#
# ***** Check specification of number of workers (== number of cores)
#
# In case of paralle jobs ('%NProcShared' and 'ntasks-per-node>1' present):
#
# Make sure that the number of workers specified in the Gaussian input file e.g.
#     '%NProcShared=4'
# does match the number of workers specified in the queueing system script
#     '--ntasks-per-node=4'
#
# For details see section "PARALLEL EXECUTION" at beginning of this script.
# 
# ***** Check memory specification
#
# If no '%Mem' statment has been specified in the Gaussian input file
# Gaussian allocates the required memory automatically. In this case
# one should monitor an interactive Gaussian job to figure out the
# actual memory requirement.
#
# Make sure that the memory specification in your Gaussian input file e.g.
#      '%Mem=4000MB'
# does match (i.e. is 2 GB below) the memory specification
# in the queueing system script:
#      '--mem=6000M'        ( == %Mem in com-file + 2000mb )
#
# For details see "HEAP MEMORY SPECIFICATION" at beginning of this script.
#
# ***** Windows user 
#
# If you have transfered the Gaussian input file from a Windows computer
# to Unix then make sure to convert the line breaks of Windows (<CR>+<LF>) 
# to Unix (only <LF>). Otherwise Gaussian will write strange error messages.
# Typical unix commands for that are: 'dos2unix' and 'unix2dos'.
#
# ***** Monitoring running jobs
#
# If you want to monitor the program running (e.g. monitor the memory
# consumption or disk IO and CPU usage), you have to login to the
# job's execution node and change to TMP_WORK_DIR (the example jobs
# runs for a few minutes only).



echo " "
echo "### Copying back tgz-archive of results to SLURM_SUBMIT_DIR ..."
echo " "
mkdir -vp "${SLURM_SUBMIT_DIR}" # if submit dir has been deleted or moved away
echo "Creating result tgz-file '${SLURM_SUBMIT_DIR}/${INPUT_FILE%.com}.tgz' ..."
cd "${TMP_BASE_DIR}"
tar -zcvf "${SLURM_SUBMIT_DIR}/${INPUT_FILE%.com}.tgz" \
    "${JOB_WORK_DIR}/${INPUT_FILE}" \
    "${JOB_WORK_DIR}/${LOG_FILE}" \
    "${JOB_WORK_DIR}/${stem}.fchk" \
    "${JOB_WORK_DIR}/${stem}.cube" \
  || { echo "ERROR: Failed to create tgz-file. Please cleanup TMP_WORK_DIR '$TMP_WORK_DIR' on host '$HOSTNAME' manually (if not done automatically by queueing system)."; exit 102; }
# Remarks:
# * Please include only those result files that are really required
#   for further steps. Everything else is a waste of disk space.



echo " "
echo "### Final cleanup: Remove TMP_WORK_DIR ..."
echo " "
cd "${TMP_BASE_DIR}"
rm -rvf "${TMP_WORK_DIR}"
echo "END_TIME               = `date +'%y-%m-%d %H:%M:%S %s'`"



echo " "
echo "### Exiting with exit code '$exit_code' ..."
echo " "
exit $exit_code

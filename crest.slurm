#!/bin/bash
#
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=1
#SBATCH --cpus-per-task=24
#SBATCH --mem-per-cpu=3600M
#SBATCH --time=0-12:00:00
#SBATCH --output=%x_%j.out
#SBATCH --error=%x_%j.err
#

echo " "
echo "### Setting up shell environment and defaults for environment vars ..."
echo " "
# Reset all language and locale dependencies (write floats with a dot "."):
unset LANG; export LC_ALL="C"
# Disable all external multi-threading => MPI is in control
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
export SLURM_CPUS_PER_TASK="${SLURM_CPUS_PER_TASK:=1}"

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
# This is a single-node jobs => use "${SCRATCH}" as base
# NEVER EVER calculate in your home directory.
if test -n "${SCRATCH}" -a -e "${SCRATCH}" -a -d "${SCRATCH}" -a "${SCRATCH}" != "/scratch" -a "${SCRATCH}" != "/tmp" -a "${SCRATCH}" != "/ramdisk"; then
	export TMP_BASE_DIR="${SCRATCH:=/tmp/${USER}}"
else
	export TMP_BASE_DIR="${TMPDIR:=/tmp/${USER}}"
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

ml purge
ml chem/crest/3.0.2

if test -z "$CREST_VERSION"; then
  echo "ERROR: Failed to load module 'chem/crest/3.0.2'\n"
  exit 101
fi
echo "CREST_VERSION            = $CREST_VERSION"
module list


echo " "
echo "### Copying input files to TMP_WORK_DIR:"
echo " "
# Remarks:
# * For example one can copy the input file(s) from a fixed path
#       cp -v $HOME/some_fixed_path/in.your-crest-input-file        $TMP_WORK_DIR/
#       cp -v $HOME/some_fixed_path/data.your-crest-input-file          $TMP_WORK_DIR/
#   or from the 'sbatch' submit directory (SLURM_SUBMIT_DIR)
#       cp -v ${SLURM_SUBMIT_DIR}/in.your-crest-input-file          $TMP_WORK_DIR/
#	cp -v ${SLURM_SUBMIT_DIR}/data.your-crest-input-file          $TMP_WORK_DIR/

# * Copy example input file of the CREST module:
export input_file=$1
cp -v "${SLURM_SUBMIT_DIR}/${input_file}.xyz" ./

echo " "
echo "### Running application ..."
echo " "

########### CREST SCRATCH DIRECTORY
echo -e "\n### Creating SCRATCH_TMP_DIR directory\n"

### $SCRATCH point to /scratch/... on ssd nodes but to /tmp/..., i.e. to RAM, on diskless nodes
SCRATCH_TMP_DIR="${SCRATCH}/${JOB_WORK_DIR}"
echo "SCRATCH_TMP_DIR           = ${SCRATCH_TMP_DIR}"
for host in $(scontrol show hostnames "$SLURM_JOB_NODELIST"); do
    echo -e "\tcreating $SCRATCH_TMP_DIR on node $host"                   
    ssh "$host" mkdir -vp "$SCRATCH_TMP_DIR"
    if [ $? != 0 ]
    then
            echo -e "\n\tERROR: the SCRATCH_TMP_DIR $SCRATCH_TMP_DIR cannot be created on the node $host"
            echo -e "\tThe job will be ended"
            exit 102
    fi
done

### Set up reasonably large OMP_STACKSIZE in case of larger systems (XTB specific settings)
##export OMP_STACKSIZE=3G
##export OMP_NUM_THREADS=$SLURM_NTASKS,1
##export OMP_MAX_ACTIVE_LEVELS=1
##export MKL_NUM_THREADS=$SLURM_NTASKS

### Execute crest simulation 
crest_start=$(date +%s)

crest "${input_file}.xyz" \
  --T ${SLURM_CPUS_PER_TASK} \
  --chrg -1 \
  --uhf 0 \
  --nozs \
  --alpb thf \
  --cluster 20 \
  2>&1 | tee "${input_file}_crest.out"

exit_code=${PIPESTATUS[0]}

crest_end=$(date +%s)

crest_time=$(( crest_end - crest_start ))

echo ""
echo "Executable finished with exit code $exit_code"

echo -e "\n\tTotal running time was: ${crest_time} s\n"

sleep 10 # Sleep some time so potential stale nfs handles can disappear
# Remarks:
# * PLEASE remove all not required files in this script.
#rm -rf file_type_1 file_type_2 ...

echo " "
echo "### Copying back tgz-archive of results to SLURM_SUBMIT_DIR ..."
echo " "
mkdir -vp "${SLURM_SUBMIT_DIR}" # if submit dir has been deleted or moved away
echo "Creating result tgz-file '${SLURM_SUBMIT_DIR}/${JOB_WORK_DIR}.tgz' ..."
cd "${TMP_BASE_DIR}"
tar -zcvf "${SLURM_SUBMIT_DIR}/${JOB_WORK_DIR}.tgz" "${JOB_WORK_DIR}" \
  || { echo "ERROR: Failed to create tgz-file. Please cleanup TMP_WORK_DIR '$TMP_WORK_DIR' on host '$HOSTNAME' manually (if not done automatically by queueing system)."; exit 102; }
# Remarks:
# * Please include only those result files that are really required
#   for further steps. Everything else is a waste of disk space.

echo " "
echo "### Final cleanup: Remove TMP_WORK_DIR ..."
echo " "
cd "${TMP_BASE_DIR}"
rm -rf "${TMP_WORK_DIR}"
echo "END_TIME               = `date +'%y-%m-%d %H:%M:%S %s'`"

echo " "
echo "### Exiting with exit code '$exit_code' ..."
echo " "
exit $exit_code



#!/bin/bash

# ENABLE COMMON FUNCTIONS
source "${BASEDIR}"/scripts/function-"${FFMPEG_KIT_BUILD_TYPE}".sh || return 1

LIB_NAME=$1
ENABLED_LIBRARY_PATH="${LIB_INSTALL_BASE}/${LIB_NAME}"

# SAFETY: preserve the previous installed library until its replacement succeeds.
BACKUP_ROOT="${BASEDIR}/prebuilt/.build-backups/$(basename "${LIB_INSTALL_BASE}")"
BACKUP_PATH="${BACKUP_ROOT}/${LIB_NAME}"
BUILD_STARTED=0
BUILD_COMPLETE=0
HAD_PREVIOUS=0

# Never overwrite an earlier recovery copy.
if [ -e "${BACKUP_PATH}" ]; then
  echo "ERROR: Recovery backup already exists: ${BACKUP_PATH}"
  echo "Build stopped safely. Inspect or recover that backup before continuing."
  exit 1
fi

finish_library_build() {
  local rc=$?
  trap - EXIT INT TERM

  if [ "${BUILD_COMPLETE}" -eq 1 ] && [ "${rc}" -eq 0 ]; then
    if [ "${HAD_PREVIOUS}" -eq 1 ]; then
      rm -rf "${BACKUP_PATH}"
    fi
    echo "$(date -Is) PASS ${ARCH} ${LIB_NAME}" >> "${BASEDIR}/build-progress.log"
    echo "CHECKPOINT: ${LIB_NAME} completed successfully for ${ARCH}"
  elif [ "${BUILD_STARTED}" -eq 1 ]; then
    echo "BUILD FAILED or interrupted: ${LIB_NAME} for ${ARCH}"
    rm -rf "${ENABLED_LIBRARY_PATH}"
    if [ "${HAD_PREVIOUS}" -eq 1 ] && [ -d "${BACKUP_PATH}" ]; then
      mkdir -p "$(dirname "${ENABLED_LIBRARY_PATH}")"
      mv "${BACKUP_PATH}" "${ENABLED_LIBRARY_PATH}"
      echo "RECOVERY: previous ${LIB_NAME} installation restored."
    else
      echo "RECOVERY: no previous installation existed; incomplete output removed."
    fi
    echo "$(date -Is) FAIL ${ARCH} ${LIB_NAME} rc=${rc}" >> "${BASEDIR}/build-progress.log"
  fi

  exit "${rc}"
}

trap finish_library_build EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

if [ -d "${ENABLED_LIBRARY_PATH}" ]; then
  mkdir -p "${BACKUP_ROOT}" || exit 1
  cp -a "${ENABLED_LIBRARY_PATH}" "${BACKUP_PATH}" || exit 1
  HAD_PREVIOUS=1
  echo "SAFETY: backed up ${LIB_NAME} before rebuilding."
fi

BUILD_STARTED=1
rm -rf "${ENABLED_LIBRARY_PATH}" || exit 1

# PREPARE PATHS & DEFINE ${INSTALL_PKG_CONFIG_DIR}
SCRIPT_PATH="${BASEDIR}/scripts/android/${LIB_NAME}.sh"
set_toolchain_paths "${LIB_NAME}"

# SET BUILD FLAGS
HOST=$(get_host)
export CFLAGS=$(get_cflags "${LIB_NAME}")
export CXXFLAGS=$(get_cxxflags "${LIB_NAME}")
export LDFLAGS=$(get_ldflags "${LIB_NAME}")
export PKG_CONFIG_LIBDIR="${INSTALL_PKG_CONFIG_DIR}"

echo -e "----------------------------------------------------------------"
echo -e "\nINFO: Building ${LIB_NAME} for ${HOST} with the following environment variables\n"
env
echo -e "----------------------------------------------------------------\n"
echo -e "INFO: System information\n"
echo -e "INFO: $(uname -a)\n"
echo -e "----------------------------------------------------------------\n"

cd "${BASEDIR}"/src/"${LIB_NAME}" || return 1

LIB_INSTALL_PREFIX="${ENABLED_LIBRARY_PATH}"
ANDROID_SYSROOT="${ANDROID_NDK_ROOT}"/toolchains/llvm/prebuilt/"${TOOLCHAIN}"/sysroot
BUILD_DIR=$(get_cmake_build_directory)

rm -rf "${LIB_INSTALL_PREFIX}" || return 1
rm -rf "${BUILD_DIR}" || return 1

# EXECUTE BUILD SCRIPT OF EACH ENABLED LIBRARY
source "${SCRIPT_PATH}"
BUILD_RC=$?

if [ "${BUILD_RC}" -ne 0 ]; then
  echo "ERROR: ${LIB_NAME} build failed with exit code ${BUILD_RC}"
  exit "${BUILD_RC}"
fi

BUILD_COMPLETE=1

#!/bin/bash
set -e

LINKER="lld"
DIR="$(readlink -f .)"
MAIN="$(readlink -f "${DIR}/..")"
CLANG_DIR="${MAIN}/clang"
CLANG_URL="https://github.com/bachnxuan/aosp_clang_mirror/releases/download/clang-r614150-16836431/clang-r614150.tar.gz"
KERNEL_DEFCONFIG="gki_defconfig vendor/pineapple_GKI.config vendor/peridot_GKI.config"

# Auto-download & extract clang-r614150 into $MAIN/clang if missing
if [ ! -x "${CLANG_DIR}/bin/clang" ]; then
    echo "No clang compiler found ... Downloading clang-r614150 from GitHub"
    mkdir -p "${CLANG_DIR}"
    if ! curl -L --progress-bar "${CLANG_URL}" -o "${MAIN}/clang-r614150.tar.gz"; then
        echo "Download failed! Aborting..."
        exit 1
    fi
    echo "Extracting toolchain..."
    tar -xzf "${MAIN}/clang-r614150.tar.gz" -C "${CLANG_DIR}" --strip-components=1 2>/dev/null || \
        tar -xzf "${MAIN}/clang-r614150.tar.gz" -C "${CLANG_DIR}"
    if [ ! -x "${CLANG_DIR}/bin/clang" ]; then
        NESTED_BIN=$(find "${CLANG_DIR}" -maxdepth 3 -type f -name "clang" -executable | head -n 1)
        if [ -n "${NESTED_BIN}" ]; then
            REAL_ROOT="$(dirname "$(dirname "${NESTED_BIN}")")"
            mv "${REAL_ROOT}"/* "${CLANG_DIR}/"
        fi
    fi
    rm -f "${MAIN}/clang-r614150.tar.gz"
fi

export PATH="${CLANG_DIR}/bin:${PATH}"
export ARCH=arm64
export SUBARCH=arm64
export KBUILD_COMPILER_STRING="$("${CLANG_DIR}/bin/clang" --version | head -n 1 | perl -pe 's/\(http.*?\)//gs' | sed -e 's/  */ /g' -e 's/[[:space:]]*$//')"

# Ensure certs/extract-cert.c has the OpenSSL 3 ENGINE guard
if grep -q '^#if __has_include(<openssl/engine.h>)$' certs/extract-cert.c; then
    echo "Applying OpenSSL 3 OPENSSL_NO_ENGINE fix to certs/extract-cert.c..."
    sed -i 's/^#if __has_include(<openssl\/engine.h>)$/#if __has_include(<openssl\/engine.h>) \&\& !defined(OPENSSL_NO_ENGINE)/' certs/extract-cert.c
fi

KERNEL_DIR="$(pwd)"
ZIMAGE_DIR="${KERNEL_DIR}/out/arch/arm64/boot"

if [ -x "./makeparallel" ]; then
    MAKE="./makeparallel"
else
    MAKE="make"
fi

BUILD_START=$(date +"%s")
blue='\033[0;34m'
cyan='\033[0;36m'
yellow='\033[0;33m'
red='\033[0;31m'
nocol='\033[0m'

MAKE_FLAGS=(
    O=out
    ARCH=arm64
    LLVM=1
    LLVM_IAS=1
    CC=clang
    LD=ld.lld
    AR=llvm-ar
    NM=llvm-nm
    OBJCOPY=llvm-objcopy
    OBJDUMP=llvm-objdump
    STRIP=llvm-strip
    READELF=llvm-readelf
    CROSS_COMPILE=aarch64-linux-gnu-
    CROSS_COMPILE_ARM32=arm-linux-gnueabi-
)

echo "**** Kernel defconfig is set to $KERNEL_DEFCONFIG ****"
echo -e "$blue***********************************************"
echo "          BUILDING KERNEL          "
echo -e "***********************************************$nocol"

make $KERNEL_DEFCONFIG "${MAKE_FLAGS[@]}"

# Prevent newer warnings in clang-r614150 from aborting the build
./scripts/config --file out/.config -d WERROR
make olddefconfig "${MAKE_FLAGS[@]}"

$MAKE -j"$(nproc --all)" "${MAKE_FLAGS[@]}"

BUILD_END=$(date +"%s")
BUILD_DURATION=$((BUILD_END - BUILD_START))

TIME="$(date "+%Y%m%d-%H%M%S")"
mkdir -p tmp
cp -fp "${ZIMAGE_DIR}/Image.gz" tmp/
cp -rp ./anykernel/* tmp/
cd tmp
7za a -mx9 tmp.zip *
cd ..
cp -fp tmp/tmp.zip "Chidori-Kernel-V2.3-peridot-${TIME}.zip"
rm -rf tmp
echo "$TIME"
printf 'Kernel build time: %02d:%02d:%02d (hh:mm:ss)\n' \
    "$((BUILD_DURATION / 3600))" \
    "$((BUILD_DURATION / 60 % 60))" \
    "$((BUILD_DURATION % 60))"
    
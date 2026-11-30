#!/bin/bash
# Script outline to install and build kernel.
# Author: Siddhant Jajoo.

set -e
set -u

OUTDIR=/tmp/aeld
KERNEL_REPO=git://git.kernel.org/pub/scm/linux/kernel/git/stable/linux-stable.git
KERNEL_VERSION=v5.15.163
BUSYBOX_VERSION=1_33_1
FINDER_APP_DIR=$(realpath $(dirname $0))
ARCH=arm64
CROSS_COMPILE=aarch64-none-linux-gnu-
export PATH="/home/youssef//arm-cross-compiler/arm-gnu-toolchain-13.3.rel1-x86_64-aarch64-none-linux-gnu/bin:$PATH"

if [ $# -lt 1 ]
then
	echo "Using default directory ${OUTDIR} for output"
else
	OUTDIR=$1
	echo "Using passed directory ${OUTDIR} for output"
fi

mkdir -p ${OUTDIR}
ROOTFOUTDIR=$(realpath "$OUTDIR")S="${OUTDIR}/rootfs"
ROOTFS="${OUTDIR}/rootfs"


cd "$OUTDIR"
if [ ! -d "${OUTDIR}/linux-stable" ]; then
    #Clone only if the repository does not exist.
	echo "CLONING GIT LINUX STABLE VERSION ${KERNEL_VERSION} IN ${OUTDIR}"
	git clone ${KERNEL_REPO} --depth 1 --single-branch --branch ${KERNEL_VERSION}
fi
if [ ! -e ${OUTDIR}/linux-stable/arch/${ARCH}/boot/Image ]; then
    cd linux-stable
    echo "Checking out version ${KERNEL_VERSION}"
    git checkout ${KERNEL_VERSION}

    # TODO: Add your kernel build steps here
    make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" mrproper
    make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
    make -j12 ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" Image
    #make -j12 ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" modules
    make -j12 ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" dtbs
fi

echo "Adding the Image in outdir"
cp "${OUTDIR}/linux-stable/arch/${ARCH}/boot/Image" "${OUTDIR}/Image"

echo "Creating the staging directory for the root filesystem"
cd "$OUTDIR"
if [ -d "${OUTDIR}/rootfs" ]
then
	echo "Deleting rootfs directory at ${OUTDIR}/rootfs and starting over"
    sudo rm  -rf ${OUTDIR}/rootfs
fi

# TODO: Create necessary base directories
mkdir -p "$ROOTFS"
cd "$ROOTFS"
mkdir -p bin dev etc home lib lib64 proc sbin sys tmp usr var
mkdir -p usr/bin usr/lib usr/sbin
mkdir -p var/log 
chmod 1777 tmp

cd "$OUTDIR"
if [ ! -d "${OUTDIR}/busybox" ]
then
    git clone https://git.busybox.net/busybox
    cd busybox
    git checkout ${BUSYBOX_VERSION}
    # TODO:  Configure busybox
    make distclean
    make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" defconfig
else
    cd busybox
fi

# TODO: Make and install busybox
echo "Building BusyBox"

make -j4 ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE"

make ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" CONFIG_PREFIX="$ROOTFS" install

cd "$ROOTFS"

echo "Library dependencies"
${CROSS_COMPILE}readelf -a bin/busybox | grep "program interpreter"
${CROSS_COMPILE}readelf -a bin/busybox | grep "Shared library"

# TODO: Add library dependencies to rootfs
SYSROOT=$(${CROSS_COMPILE}gcc -print-sysroot)

echo "Cross-compiler sysroot: $SYSROOT"

# Get the required dynamic loader path
INTERPRETER=$(${CROSS_COMPILE}readelf -l bin/busybox |
    sed -n 's/.*Requesting program interpreter: \(.*\)].*/\1/p')

# Copy the dynamic loader
mkdir -p "$ROOTFS$(dirname "$INTERPRETER")"

cp -L "$SYSROOT$INTERPRETER" "$ROOTFS$INTERPRETER"

# Copy the standard runtime libraries
for LIB in libc.so.6 libm.so.6 libresolv.so.2 libgcc_s.so.1; do

    LIB_PATH=$(${CROSS_COMPILE}gcc -print-file-name="$LIB")

    if [ -f "$LIB_PATH" ]; then
        cp -L "$LIB_PATH" "$ROOTFS/lib64/$LIB"
    else
        echo "Error: Library not found: $LIB"
        exit 1
    fi

done

# TODO: Make device nodes
echo "Creating device nodes"

sudo mknod -m 666 "$ROOTFS/dev/null" c 1 3

sudo mknod -m 600 "$ROOTFS/dev/console" c 5 1
# TODO: Clean and build the writer utility


echo "Building writer application"

cd "$FINDER_APP_DIR"

make clean

make CROSS_COMPILE="$CROSS_COMPILE"

# TODO: Copy the finder related scripts and executables to the /home directory
# on the target rootfs
echo "Copying finder application"

cp "$FINDER_APP_DIR/writer" "$ROOTFS/home/"

cp "$FINDER_APP_DIR/finder.sh" "$ROOTFS/home/"

cp "$FINDER_APP_DIR/finder-test.sh" "$ROOTFS/home/"

cp -rL "$FINDER_APP_DIR/conf" "$ROOTFS/home/"

if [ -f "$FINDER_APP_DIR/autorun-qemu.sh" ]; then
    cp "$FINDER_APP_DIR/autorun-qemu.sh" "$ROOTFS/home/"
fi

chmod +x "$ROOTFS/home/"*.sh
# TODO: Chown the root directory
echo "Setting root filesystem ownership"

sudo chown -R root:root "$ROOTFS"
# TODO: Create initramfs.cpio.gz
echo "Creating initramfs.cpio.gz"

cd "$ROOTFS"

find . -print0 | sudo cpio --null -ov --format=newc > "${OUTDIR}/initramfs.cpio"

gzip -f "${OUTDIR}/initramfs.cpio"

echo "Build completed successfully"

echo "Kernel: ${OUTDIR}/Image"
echo "Root filesystem: ${OUTDIR}/initramfs.cpio.gz"

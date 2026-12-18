#!/bin/bash
set -e

cd ios

# Compile static libraries

# ARM64 Device
scons target=$2 arch=arm64 plugin=$1 version=$3
# ARM7 Device: Godot 3 only. Godot 4 exports arm64 only, and current iOS SDKs
# cannot build armv7 (simd headers use NEON FMA intrinsics armv7 lacks).
if [[ "$3" == "3.x" ]];
then
    scons target=$2 arch=armv7 plugin=$1 version=$3
fi
# x86_64 Simulator
scons target=$2 arch=x86_64 simulator=yes plugin=$1 version=$3

# Creating a fat libraries for device and simulator
# lib<plugin>.<arch>-<simulator|ios>.<release|debug|release_debug>.a

if [[ "$3" == "3.x" ]];
then
    lipo -create "./bin/lib$1.x86_64-simulator.$2.a" \
        "./bin/lib$1.armv7-iphone.$2.a" \
        "./bin/lib$1.arm64-iphone.$2.a" \
        -output "./bin/$1.$2.a"
else
    lipo -create "./bin/lib$1.x86_64-simulator.$2.a" \
        "./bin/lib$1.arm64-ios.$2.a" \
        -output "./bin/$1.$2.a"
fi

cd ..

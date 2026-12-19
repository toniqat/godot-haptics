#!/usr/bin/env bash
set -e

source ./build.env
source ./scripts/utils.sh

CACHE_DIR=${ANDROID_CACHE_DIR}
BUILD_VERSIONS=($([ ! -z "$1" ] && echo $1 || echo ${ANDROID_TEMPLATES[@]}))
AAR_OUTPUT_PATH=android/app/build/outputs/aar
RELEASE_FOLDER=.release/android
ADDON_NAME=${ANDROID_ADDON_NAME}

echo ">> Init release folder..."
mkdir -p $RELEASE_FOLDER

# Godot 4.2+ (plugin v2): one AAR serves every version, so it is built once
# and released as a version-free addon zip: the editor addon (plugin, updater),
# the Godot 4 autoload as Haptics.gd and the AAR. The publish job of
# .github/workflows/release.yml merges it into haptics-<version>.zip.
V2_BUILT=0

# Build template for all versions (or provided version)
for version in "${BUILD_VERSIONS[@]}"; do
    if is_android_v2 $version; then
        if [ $V2_BUILT -eq 1 ]; then
            echo ">> $version: covered by the v2 addon already built"
            continue
        fi
        echo ">> Building android plugin v2 (Godot 4.2+), requested by $version"

        rm -rf $AAR_OUTPUT_PATH/*
        cd android
        ./gradlew assembleRelease -PgodotPluginApi=v2 -PgodotLibV2=${ANDROID_V2_GODOT_LIB}
        cd ..

        STAGE=$(mktemp -d)
        mkdir -p $STAGE/addons/$ADDON_NAME/bin
        cp ${ANDROID_ADDON_DIR}/plugin.cfg ${ANDROID_ADDON_DIR}/*.gd $STAGE/addons/$ADDON_NAME/
        cp autoload/godot_4/Haptics.gd $STAGE/addons/$ADDON_NAME/Haptics.gd
        cp $AAR_OUTPUT_PATH/app-release.aar $STAGE/addons/$ADDON_NAME/bin/${ADDON_NAME}-release.aar
        ROOT=$(pwd)
        (cd $STAGE && zip -r $ROOT/$RELEASE_FOLDER/android-plugin-v2-godot-4.2+.zip addons)
        rm -rf $STAGE
        V2_BUILT=1
        continue
    fi

    echo ">> Building android template version: $version (plugin v1)"

    echo "- Cleaning..."
    rm -rf $AAR_OUTPUT_PATH/*

    echo "- Install Android template..."
    ./scripts/android/install.sh $version

    echo "- Preparing build template..."
    # Remove other templates
    find "android/app/libs" -name "*.aar" -type f -delete
    # Copy matching godot aar template
    AAR_FILE=$(get_android_template_file_name $version)
    cp ${CACHE_DIR}/${AAR_FILE} android/app/libs/${AAR_FILE}

    echo "- Building lib..."
    cd android
    ./gradlew assembleRelease -PgodotPluginApi=v1
    cd ..

    echo ">> Release to zip file..."
    mv $AAR_OUTPUT_PATH/app-release.aar $AAR_OUTPUT_PATH/${PLUGIN_NAME}-release.aar
    zip -j $RELEASE_FOLDER/android-template-${version}.zip \
        $AAR_OUTPUT_PATH/${PLUGIN_NAME}-release.aar \
        android/${GDAP_FILE}
done

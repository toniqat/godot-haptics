#!/bin/bash
set -e

source ./build.env
source ./scripts/utils.sh

CACHE_DIR=${ANDROID_CACHE_DIR}
BUILD_VERSION=$([ ! -z "$1" ] && echo $1 || echo ${DEFAULT_ANDROID_TEMPLATE})
AAR_OUTPUT_PATH=android/app/build/outputs/aar

echo ">> Cleaning..."
rm -rf $AAR_OUTPUT_PATH/*

if is_android_v2 $BUILD_VERSION; then
    # v2 compiles against godot-lib from Maven Central: nothing to install.
    echo ">> Building lib (plugin v2, Godot 4.2+)..."
    cd android
    ./gradlew assembleRelease -PgodotPluginApi=v2 -PgodotLibV2=${ANDROID_V2_GODOT_LIB}
    cd ..

    # Copy the addon into the example (for faster development)
    EXAMPLE_ADDON=$(get_example_path $BUILD_VERSION)/addons/${ANDROID_ADDON_NAME}
    echo ">> Copy addon to example: $EXAMPLE_ADDON"
    mkdir -p $EXAMPLE_ADDON/bin
    cp ${ANDROID_ADDON_DIR}/plugin.cfg ${ANDROID_ADDON_DIR}/export_plugin.gd $EXAMPLE_ADDON/
    cp $AAR_OUTPUT_PATH/app-release.aar $EXAMPLE_ADDON/bin/${ANDROID_ADDON_NAME}-release.aar
    exit 0
fi

echo ">> Install Android template..."
./scripts/android/install.sh $BUILD_VERSION

echo ">> Preparing build template..."
# Remove other templates
find "android/app/libs" -name "*.aar" -type f -delete
# Copy matching godot aar template
AAR_FILE=$(get_android_template_file_name $BUILD_VERSION)
cp ${CACHE_DIR}/${AAR_FILE} android/app/libs/${AAR_FILE}

echo ">> Building lib (plugin v1)..."
cd android
./gradlew assembleRelease -PgodotPluginApi=v1
cd ..

# Copy to example if possible (for faster development)
EXAMPLE_PATH=$(get_example_path $BUILD_VERSION)/android/plugins

if [ -d $EXAMPLE_PATH ]
then
    echo ">> Copy plugin to example"

    cp $AAR_OUTPUT_PATH/app-release.aar $EXAMPLE_PATH/${PLUGIN_NAME}-release.aar
    cp android/${GDAP_FILE} $EXAMPLE_PATH/
fi

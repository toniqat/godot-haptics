# HapticsTriggers: trigger rumble (Xbox One / Series impulse triggers),
# DualSense adaptive triggers and DualSense HD haptics for desktop Godot 4.5+,
# which the engine does not expose. See README.md.
#
#   cmake -S gdextension -B build/triggers -DCMAKE_BUILD_TYPE=Release
#   cmake --build build/triggers --config Release
#
# The library lands in addon/HapticsTriggers/bin/.
cmake_minimum_required(VERSION 3.24)
project(haptics_triggers LANGUAGES C CXX)

include(FetchContent)

# Same SDL as the Godot engine vendors (thirdparty/README.md), so that on macOS
# the Objective-C classes SDL defines match the engine's copy byte for byte
# (see README.md, "Two SDLs in one process").
set(HAPTICS_SDL_TAG "release-3.4.20" CACHE STRING "SDL3 git tag")
set(HAPTICS_GODOT_CPP_TAG "godot-4.5-stable" CACHE STRING "godot-cpp git tag (oldest engine supported)")

if(APPLE)
    set(CMAKE_OSX_ARCHITECTURES "arm64;x86_64" CACHE STRING "" FORCE)
    set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "" FORCE)
endif()
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
if(MSVC)
    # Static CRT: one DLL, no redistributable needed.
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
endif()

# --- SDL3: joystick + gamepad only, static ------------------------------------
# HIDAPI is compiled in for the PS5 driver alone (DualSense adaptive triggers).
# Every HIDAPI driver stays off at run time until the project enables
# DualSense support, and then only the PS5 one (src/haptics_triggers.cpp).
set(SDL_SHARED OFF CACHE BOOL "" FORCE)
set(SDL_STATIC ON CACHE BOOL "" FORCE)
set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
set(SDL_TESTS OFF CACHE BOOL "" FORCE)
set(SDL_EXAMPLES OFF CACHE BOOL "" FORCE)
set(SDL_INSTALL OFF CACHE BOOL "" FORCE)
foreach(subsystem VIDEO GPU RENDER CAMERA HAPTIC POWER DIALOG TRAY)
    set(SDL_${subsystem} OFF CACHE BOOL "" FORCE)
endforeach()
# Audio: DualSense HD haptics write to the pad's USB audio device. Started only
# on first use (src/haptics_triggers.cpp, ensure_audio). On Linux SDL loads
# PipeWire / PulseAudio / ALSA at run time; their headers are needed to build.
set(SDL_AUDIO ON CACHE BOOL "" FORCE)
set(SDL_JOYSTICK ON CACHE BOOL "" FORCE)
set(SDL_SENSOR ON CACHE BOOL "" FORCE)
set(SDL_HIDAPI ON CACHE BOOL "" FORCE)
set(SDL_HIDAPI_JOYSTICK ON CACHE BOOL "" FORCE)
set(SDL_HIDAPI_LIBUSB OFF CACHE BOOL "" FORCE)
set(SDL_VIRTUAL_JOYSTICK OFF CACHE BOOL "" FORCE)

FetchContent_Declare(SDL3
    GIT_REPOSITORY https://github.com/libsdl-org/SDL.git
    GIT_TAG ${HAPTICS_SDL_TAG}
    GIT_SHALLOW ON)

# --- godot-cpp ----------------------------------------------------------------
set(GODOTCPP_TARGET "template_release" CACHE STRING "" FORCE)
FetchContent_Declare(godot-cpp
    GIT_REPOSITORY https://github.com/godotengine/godot-cpp.git
    GIT_TAG ${HAPTICS_GODOT_CPP_TAG}
    GIT_SHALLOW ON)

FetchContent_MakeAvailable(SDL3 godot-cpp)

# --- the extension ------------------------------------------------------------
add_library(haptics_triggers SHARED
    src/haptics_triggers.cpp
    src/register_types.cpp)
target_compile_features(haptics_triggers PRIVATE cxx_std_17)
target_link_libraries(haptics_triggers PRIVATE godot::cpp SDL3::SDL3-static)

if(WIN32)
    set(HAPTICS_PLATFORM "windows.x86_64")
elseif(APPLE)
    set(HAPTICS_PLATFORM "macos.universal")
    # Export only the entry point, so none of the SDL symbols in this library
    # is visible to the process.
    target_link_options(haptics_triggers PRIVATE "-Wl,-exported_symbol,_haptics_triggers_library_init")
else()
    set(HAPTICS_PLATFORM "linux.x86_64")
    target_link_options(haptics_triggers PRIVATE "-Wl,--exclude-libs,ALL")
endif()

set(HAPTICS_BIN_DIR "${CMAKE_CURRENT_SOURCE_DIR}/addon/HapticsTriggers/bin")
set_target_properties(haptics_triggers PROPERTIES
    OUTPUT_NAME "haptics_triggers.${HAPTICS_PLATFORM}"
    PREFIX "lib"
    RUNTIME_OUTPUT_DIRECTORY "${HAPTICS_BIN_DIR}"
    LIBRARY_OUTPUT_DIRECTORY "${HAPTICS_BIN_DIR}")
foreach(config Debug Release RelWithDebInfo MinSizeRel)
    string(TOUPPER ${config} CONFIG)
    set_target_properties(haptics_triggers PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY_${CONFIG} "${HAPTICS_BIN_DIR}"
        LIBRARY_OUTPUT_DIRECTORY_${CONFIG} "${HAPTICS_BIN_DIR}")
endforeach()

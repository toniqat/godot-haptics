# Develop

This is the full guide of how to start develop with this plugin.

Just install [requirements](#requirements) tools and make sure it work. The rest is pretty simple cause i have writed automation script to build and release. Yay.

## Table of Contents
  - [Requirements](#requirements)
  - [Project Structure](#project-structure)
  - [Workflow](#workflow)
  - [Test builds](#test-builds)
  - [Releasing](#releasing)
  - [Scripts](#scripts)
    - [Android](#android-scripts)
    - [iOS](#ios-scripts)

## Requirements

> Android Plugin

- Android Studio (prefer latest) & related sdk ([Download](https://developer.android.com))
- Java 17

> iOS Plugin

- XCode (prefer latest)
- Python 3.x - ([Install](https://docs.python-guide.org/starting/install3/osx/))
- Scon ([Install](https://scons.org/doc/production/HTML/scons-user/ch01s02.html))


## Project Structure

```
.
└── root/
    ├── android/        - Android plugin (v1 + v2 builds, android/addon = Godot 4.2+ editor addon: AAR export, autoload, auto update)
    ├── ios/            - iOS plugin
    ├── gdextension/    - HapticsTriggers: desktop trigger rumble (CMake, see its README)
    ├── autoload/       - Autoload file to load Singleton plugin
    ├── scripts/        - Scripts to install, build, release for Android/iOS (scripts/ci: CI helpers)
    ├── example/        - Example of how to use the plugin
    ├── docs/           - Roadmap, engine PR draft (docs/engine-pr)
    ├── .cache/         - Cache folder to download building templates, headers
    ├── .release/       - When release a plugin, it will be here
    └── build.env       - Plugin build enviroment
```

## Workflow

### Android

The Android plugin builds in one of two formats, picked from the Godot version:

| Godot | Format | Built against | Output |
|---|---|---|---|
| 4.2+ | v2: editor addon (`android/addon/Haptics/`) + AAR | `org.godotengine:godot:4.2.0.stable` from Maven Central (`ANDROID_V2_GODOT_LIB` in `build.env`) | one `android-plugin-v2-godot-4.2+.zip` for every 4.2+ version (a release merges it into `haptics-<version>.zip`, see [Releasing](#releasing)) |
| 3.x, 4.0, 4.1 | v1: AAR + `Haptics.gdap` | the per-version `godot-lib*.aar` (`install.sh`) | `android-template-<version>.zip` |

Gradle takes the format as `-PgodotPluginApi=v1|v2`; the only difference is the
manifest (`android/app/src/v1` / `src/v2`). The scripts pass it for you.

Coding android plugin in `./android` folder, then run:

```sh
./scripts/android/build.sh <version>
```

For 4.2+ this copies the addon (`plugin.cfg`, `*.gd`) and the AAR into `example/godot_4/addons/Haptics/`
(the `bin/` folder is gitignored). For older versions it copies into the
example's `android/plugins` if you have installed the Android build template.

### iOS

Coding iOS plugin in `./ios` folder

Then run:

```sh
./scripts/android/build <version>
```

The plugin will build and also copy to the example, just export the ios project (make sure to check the plugin in export preset)

And done, everything is ready to test :)

## Test builds

`.github/workflows/test-builds.yml` exports the Godot 4 example for the
hardware pass. Run it from the Actions tab (*Test builds* > *Run workflow*,
optional Godot version, default 4.5). It uploads three artifacts:

| Artifact | What | Install |
|---|---|---|
| `haptics-example-windows` | exe with the HapticsTriggers DLL next to it | unzip and run |
| `haptics-example-android` | debug APK, signed with a throwaway debug key | `adb install -r haptics-example.apk`, or copy to the phone |
| `haptics-example-ios` | unsigned IPA (debug) | sign and install with Sideloadly or AltStore and a free Apple ID; the profile expires after 7 days, then install again |

[`scripts/ci/setup_godot.sh`](./scripts/ci/setup_godot.sh) downloads the
editor and keeps only the export templates the platform needs (cached per
version). The iOS job exports the Xcode project only and archives it with
signing off; the Android job switches the preset from AAB to APK. Both edits
happen on the runner, not in the repository.

## Releasing

1. Raise `version` in `android/addon/Haptics/plugin.cfg` (and the example's copy), commit.
2. Tag the commit `v<version>` and push the tag.

`.github/workflows/release.yml` then checks that the tag matches `plugin.cfg`,
builds everything (Godot versions: `BUILD_VERSIONS` in the workflow) and
publishes a GitHub Release with:

| Asset | Content |
|---|---|
| `haptics-<version>.zip` | `addons/Haptics/` (`plugin.cfg`, `export_plugin.gd`, `updater.gd`, `autoload/godot_4/Haptics.gd` as `Haptics.gd`, the v2 AAR) and `addons/HapticsTriggers/` (Windows, macOS, Linux libraries) |
| `ios-template-<godot>.zip` | `haptics/` for `ios/plugins`, one per Godot version |
| `android-template-<godot>.zip` | plugin v1, only for versions below 4.2 |

A run from the Actions tab (*Run workflow*) builds the same artifacts and
publishes nothing.

The editor auto update (`android/addon/Haptics/updater.gd`, off until the
project setting `haptics/auto_update` is ticked) installs from those assets by
name, so keep the names and the paths inside the zips. It compares the release
tag with the installed `plugin.cfg` version: a release whose `plugin.cfg` is
older than its tag would be installed at every check, hence the tag check.

The update check is throttled through `toniqat_update_check.cfg` in the editor
data folder, a file shared with godot-sequencer's updater
(`addons/cine_sequencer/editor/updater.gd`). The "Shared throttle" block in
both scripts (file name, keys, `CHECK_INTERVAL`, `is_due`, `round_open`) must
stay the same: change one, change the other.

## Scripts

### Android Scripts

> [install.sh](./scripts/android/install.sh)

Install godot-lib.aar, which require to build Android plugin.

(Will install default version in [build.env](./build.env) if no version provided)

Example:

```sh
./scripts/android/install.sh 3.5
```

> [build.sh](./scripts/android/build.sh)

Install and build the Android plugin

This will also copy builded file to the example projects (if you have install android custom template)

(Will build default version in [build.env](./build.env) if no version provided)

Example:

```sh
./scripts/android/build.sh 3.5
```

> [release.sh](./scripts/android/release.sh)

Build and release an Android plugin, the output will be in `.release/android/` folder.

(Will build and release all support versions in [build.env](./build.env) if no version provided)

Example:

```sh
# Release a specific version
./scripts/android/release.sh 3.5

# Release all version
./scripts/android/release.sh
```

### iOS Scripts

> [install.sh](./scripts/ios/install.sh)

Install godot extracted headers, which require to build iOS plugin.

(Will install default version in [build.env](./build.env) if no version provided)

Example:

```sh
./scripts/ios/install.sh 3.5
```

> [build.sh](./scripts/ios/build.sh)

Install and build the iOS plugin

This will also copy builded file to the example projects has exported ios project to `exported/ios`)

(Will build default version in [build.env](./build.env) if no version provided)

Example:

```sh
./scripts/ios/build.sh 3.5
```

> [release.sh](./scripts/ios/release.sh)

Build and release an iOS plugin, the output will be in `.release/ios/` folder.

(Will build and release all support versions in [build.env](./build.env) if no version provided)

Example:

```sh
# Release a specific version
./scripts/ios/release.sh 3.5

# Release all version
./scripts/ios/release.sh
```
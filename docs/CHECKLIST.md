# Verification checklist

Everything in the [roadmap](HAPTICS_ROADMAP.md) is implemented. What is left is checking it: first CI runs, then the
hardware pass. This page lists each check once, in the order to run them. Tick a box when it passes; when one fails,
note it here and open the fix.

How to run a hardware check: open the example's **Checklist** tab on the device, set each result, **Save report**, and
copy the report to [hardware-results](hardware-results/README.md) (steps there). The check ids in brackets below are the
ids in that tab (`example/godot_4/screens/checklist.gd`).

Hardware on hand: Xbox pad on Windows, an Android phone, an iPhone. No Mac, no Linux machine, no DualSense.

## 1. CI first runs

Nothing has run in GitHub Actions yet.

- [ ] **Test builds** (`test-builds.yml`, run by hand from the Actions tab, Godot 4.5)
  - [ ] Windows job: `haptics-example-windows` artifact (exe + pck + `HapticsTriggers` dll)
  - [ ] Android job: `haptics-example-android` artifact is a debug **APK** (not an AAB), v2 AAR inside
  - [ ] iOS job: `haptics-example-ios` artifact is an unsigned IPA that Sideloadly / AltStore accepts
- [ ] **Release** (`release.yml`, by hand or on a tag)
  - [ ] `build-triggers` on `ubuntu-latest`: first Linux build of HapticsTriggers (`linux.x86_64`, `libudev-dev`)
  - [ ] `build-triggers` on Windows and macOS still pass with the HD haptics (SDL audio) code
  - [ ] Android v1 / v2 and iOS jobs for 4.5 and 4.7
  - [ ] On a tag `v<plugin.cfg version>`: `check-version` passes, `publish` creates the release with
        `haptics-<version>.zip` (`addons/Haptics/` with `Haptics.gd`, `updater.gd` and the AAR,
        `addons/HapticsTriggers/` with three libraries) and the `ios-template-*.zip` files
- [ ] **Auto update** (needs two releases, or an install with a lowered `plugin.cfg` version)
  - [ ] `haptics/auto_update` off: no request, nothing changes
  - [ ] On: 5 s after editor start the Output panel says `[Haptics] updated to <version>`, the three
        folders hold the release files, a second start asks nothing (`toniqat_update_check.cfg`)
  - [ ] With Cine Sequencer in the same project: both check in the same editor start

## 2. Windows, Xbox pad (Godot 4)

Windows build from section 1. USB first, then Bluetooth. Report per connection
(`windows-xbox-series-usb.md`, `windows-xbox-series-bt.md`).

- [ ] Every Kind is felt (`kinds_felt`) and distinct (`kinds_distinct`)
- [ ] Multi-pulse kinds keep their rests (`rests`)
- [ ] A new call cancels the old one (`cancel`)
- [ ] Focus loss stops rumble (`focus`)
- [ ] Unplugging mid-rumble is clean (`unplug`)
- [ ] `pad_intensity` scales (`intensity`), `enabled = false` silences (`disabled`)
- [ ] HapticsTriggers: trigger rumble alone (`triggers`), triggers + motors in one step (`triggers_motors`)
- [ ] Godot input unaffected with the extension loaded (`input_ok`)
- [ ] Two identical pads map to the right devices (`two_pads`), if a second pad is available
- [ ] Bluetooth: all of the above again
- [ ] **Pattern tuning**: tune `_PAD_PATTERNS` (table ERM) in the **Tuner** tab, **Export all**, paste over the ones
      in `autoload/godot_4/Haptics.gd` (and the example's copy, and the Godot 3 autoload), commit
- [ ] The Tuner status line says the Xbox pad "uses ERM"

## 3. Android phone

Debug APK from section 1.

- [ ] Plugin found (`Engine.has_singleton("Haptics")`), `VIBRATE` permission merged into the manifest
- [ ] Every Kind felt on the body (`body_kinds`), `waveform()` felt
- [ ] `rumble_steps` timing on the body (`body_steps`)
- [ ] `play_ahap` returns false (`body_ahap`: false is a pass on Android)
- [ ] Background / foreground, feedback still works (`body_resume`)
- [ ] Bluetooth pad connected to the phone rumbles when it pressed last (`body_pad`, `start_joy_vibration`)

## 4. iPhone

Unsigned IPA from section 1, sideloaded (free Apple ID: reinstall every 7 days).

- [ ] Every Kind felt on the body (`body_kinds`)
- [ ] `rumble_steps` timing on the body, played as AHAP (`body_steps`)
- [ ] iOS 13+: `play_ahap` plays (`body_ahap`)
- [ ] Background / foreground restarts the haptic engine (`body_resume`)
- [ ] Bluetooth pad connected to the phone rumbles when it pressed last (`body_pad`)
- [ ] iOS 12 launches (weak-linked CoreHaptics), only if an iOS 12 device exists

## 5. Godot 3, Xbox pad on Windows

Run `example/godot_3` with Godot 3.6 (no Checklist tab there; check by hand and write the report yourself). Headless
smoke test already passed.

- [ ] Every Kind felt and distinct on the pad
- [ ] The rumble sequence keeps its rests; a new call cancels the old one
- [ ] Focus loss stops rumble; unplugging mid-rumble is clean
- [ ] Route / pad status line follows the last input device (pad, then mouse / keyboard)

## 6. Engine patch build (optional)

The draft in [engine-pr](engine-pr/README.md) is not submitted; checking it only matters if that decision changes.

- [ ] Xbox Series pad with the patched editor build: run the Checklist tab, update the table in `engine-pr/README.md`

## 7. Needs hardware not on hand (stays experimental)

Listed so nothing is forgotten. Until someone checks these, the README and gdextension README keep them labelled
experimental.

**DualSense, Windows (USB and Bluetooth)**
- [ ] Adaptive triggers: resistance (`ds_resistance`), weapon (`ds_weapon`), vibration (`ds_vibration`)
- [ ] Main rumble keeps working with a trigger effect on (`ds_rumble`); Off / Stop / focus loss release (`ds_release`)
- [ ] Lightbar and player lights after the first trigger effect (`ds_lights`)
- [ ] HD haptics over USB: audio device found (`hd_found`, Bluetooth: none found is a pass), every Kind on the actuators
      with nothing from the speakers (`hd_kinds`), Stop / focus loss silence them (`hd_release`)
- [ ] DualSense and Switch Pro report `Actuator.LINEAR` (Tuner status line "uses LINEAR"), DualShock 4 `ERM`
- [ ] `_PAD_PATTERNS_LINEAR` tuned on a DualSense or Switch Pro (Tuner, table LINEAR); `set_pad_pattern()` feels right
- [ ] DualShock 4 and Switch Pro: Kinds felt (section 2 checks)

**macOS**
- [ ] HapticsTriggers (GameController): Xbox trigger rumble, DualSense triggers and HD haptics (CoreAudio)
- [ ] Godot 3: pads with an IOKit force feedback driver

**Linux**
- [ ] HapticsTriggers: Xbox over Bluetooth through hidraw (with the udev rule from the gdextension README); without
      access `has_trigger_rumble()` is false and nothing breaks
- [ ] Main motors of that pad go through the extension (one writer per pad) and Godot input still works
- [ ] DualSense HD haptics through PipeWire / PulseAudio (4.0 profile)
- [ ] Godot 3: evdev `FF_RUMBLE` pads (`xpad`, `hid-sony`, `hid-nintendo`)

Known risks to watch in any cell: DualSense over Bluetooth has reduced features in some stacks; with Steam Input on,
pads show up as XInput and rumble goes through Steam.

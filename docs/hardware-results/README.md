# Hardware results

Reports from the hardware pass ([roadmap section 4](../HAPTICS_ROADMAP.md#4-hardware-pass)).

## How to make one

1. Run the example project (`example/godot_4`) on the device, with the
   HapticsTriggers extension built into `addons/HapticsTriggers/bin/` for the
   desktop trigger checks.
2. Open the **Checklist** tab (pad: shoulder buttons switch tabs). Press each
   check's buttons, set its result, add notes where something felt off.
3. Press **Save report**. The screen shows where the file went
   (`user://haptics_report_<os>_<time>.md`, also on the clipboard).
4. Copy it here, renamed to say what was tested, e.g.
   `windows-xbox-series-usb.md`, and commit it.

Pattern tuning goes through the **Tuner** tab: pick the table (ERM or LINEAR,
it starts on the one the connected pad uses), then **Export all** puts new
`_PAD_PATTERNS` and `_PAD_PATTERNS_LINEAR` on the clipboard (and in
`user://haptics_pad_patterns.gd`) to paste over the ones in
`autoload/godot_4/Haptics.gd`.

## Files

| File | What |
|---|---|
| `README.md` | This page. Reports go next to it, one per platform / pad / connection |

// Base values from: https://github.com/ionic-team/capacitor-plugins/blob/main/haptics/android/src/main/java/com/capacitorjs/plugins/haptics/arguments/HapticsImpactType.java
// SOFT and RIGID added here to mirror UIImpactFeedbackStyle on iOS 13+:
// soft = longer and duller, rigid = shorter and harder than the base styles.
package vn.kyoz.godot.haptics;


public enum HapticsImpactType implements HapticsVibrationType {
    LIGHT("LIGHT", new long[] { 0, 50 }, new int[] { 0, 110 }, new long[] { 0, 20 }),
    MEDIUM("MEDIUM", new long[] { 0, 43 }, new int[] { 0, 180 }, new long[] { 0, 43 }),
    HEAVY("HEAVY", new long[] { 0, 60 }, new int[] { 0, 255 }, new long[] { 0, 61 }),
    SOFT("SOFT", new long[] { 0, 70 }, new int[] { 0, 90 }, new long[] { 0, 70 }),
    RIGID("RIGID", new long[] { 0, 25 }, new int[] { 0, 255 }, new long[] { 0, 25 });

    private final String type;
    private final long[] timings;
    private final int[] amplitudes;
    private final long[] oldSDKPattern;

    HapticsImpactType(String type, long[] timings, int[] amplitudes, long[] oldSDKPattern) {
        this.type = type;
        this.timings = timings;
        this.amplitudes = amplitudes;
        this.oldSDKPattern = oldSDKPattern;
    }

    // Style ints are shared with iOS (see HapticsImpactStyle in haptics.h),
    // so the GDScript side can pass one number to either platform.
    public static HapticsImpactType fromStyle(int style) {
        switch (style) {
            case 0:
                return LIGHT;
            case 2:
                return HEAVY;
            case 3:
                return SOFT;
            case 4:
                return RIGID;
            case 1:
            default:
                return MEDIUM;
        }
    }

    @Override
    public long[] getTimings() {
        return timings;
    }

    @Override
    public int[] getAmplitudes() {
        return amplitudes;
    }

    @Override
    public long[] getOldSDKPattern() {
        return oldSDKPattern;
    }
}

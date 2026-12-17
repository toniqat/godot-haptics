// Source: https://github.com/ionic-team/capacitor-plugins/blob/main/haptics/android/src/main/java/com/capacitorjs/plugins/haptics/arguments/HapticsNotificationType.java
package vn.kyoz.godot.haptics;


public enum HapticsNotificationType implements HapticsVibrationType {
    SUCCESS("SUCCESS", new long[] { 0, 35, 65, 21 }, new int[] { 0, 250, 0, 180 }, new long[] { 0, 35, 65, 21 }),
    WARNING(
        "WARNING",
        new long[] { 0, 30, 40, 30, 50, 60 },
        // Capacitor ships every amplitude at 255, which also vibrates the 40 / 50 ms
        // rests and blurs the three pulses into one buzz. Odd indices are the rests.
        new int[] { 0, 255, 0, 255, 0, 255 },
        new long[] { 0, 30, 40, 30, 50, 60 }
    ),
    ERROR("ERROR", new long[] { 0, 27, 45, 50 }, new int[] { 0, 120, 0, 250 }, new long[] { 0, 27, 45, 50 });

    private final String type;
    private final long[] timings;
    private final int[] amplitudes;
    private final long[] oldSDKPattern;

    HapticsNotificationType(String type, long[] timings, int[] amplitudes, long[] oldSDKPattern) {
        this.type = type;
        this.timings = timings;
        this.amplitudes = amplitudes;
        this.oldSDKPattern = oldSDKPattern;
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

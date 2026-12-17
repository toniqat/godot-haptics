package vn.kyoz.godot.haptics;

import android.app.Activity;
import android.content.Context;
import android.os.Vibrator;
import android.os.VibratorManager;
import android.os.VibrationEffect;
import android.os.Build;
import android.util.Log;

import androidx.annotation.NonNull;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.UsedByGodot;

public class Haptics extends GodotPlugin {
    private static final String TAG = "GodotHaptics";
    private Activity activity;
    private Context context;
    private final Vibrator vibrator;


    public Haptics(Godot godot) {
        super(godot);
        activity = getActivity();
        context = activity.getApplicationContext();

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibratorManager vibratorManager = (VibratorManager) context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE);
            this.vibrator = vibratorManager.getDefaultVibrator();
        } else {
            this.vibrator = getDeprecatedVibrator(context);
        }
    }

    @NonNull
    @Override
    public String getPluginName() {
        return getClass().getSimpleName();
    }


    @SuppressWarnings("deprecation")
    private Vibrator getDeprecatedVibrator(Context context) {
        return (Vibrator) context.getSystemService(Context.VIBRATOR_SERVICE);
    }

    @SuppressWarnings({ "deprecation" })
    private void vibratePre26(long[] pattern, int repeat) {
        vibrator.vibrate(pattern, repeat);
    }

    // Single funnel for every waveform-based effect, so amplitude scaling and
    // the pre-Oreo fallback live in exactly one place.
    private void play(HapticsVibrationType type, float intensity) {
        if (vibrator == null || !vibrator.hasVibrator()) {
            return;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(
                    type.getTimings(), scaleAmplitudes(type.getAmplitudes(), intensity), -1));
        } else {
            // Pre-26 has no amplitude control at all — only on/off timings.
            vibratePre26(type.getOldSDKPattern(), -1);
        }
    }

    // Amplitude 0 means "silent gap" in a waveform, so it must stay 0.
    // Anything audible is scaled but never allowed to reach 0, which would
    // silently turn a weak tap into no tap.
    private int[] scaleAmplitudes(int[] amplitudes, float intensity) {
        if (intensity >= 1.0f) {
            return amplitudes;
        }
        float clamped = Math.max(0.0f, Math.min(1.0f, intensity));
        int[] scaled = new int[amplitudes.length];
        for (int i = 0; i < amplitudes.length; i++) {
            if (amplitudes[i] <= 0) {
                scaled[i] = 0;
            } else {
                scaled[i] = Math.max(1, Math.min(255, Math.round(amplitudes[i] * clamped)));
            }
        }
        return scaled;
    }

    // --- capability ------------------------------------------------------

    @UsedByGodot
    public boolean is_supported() {
        return vibrator != null && vibrator.hasVibrator();
    }

    @UsedByGodot
    public boolean has_amplitude_control() {
        if (vibrator == null) {
            return false;
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            return vibrator.hasAmplitudeControl();
        }
        return false;
    }

    // No-op. Exists so callers can warm the Taptic Engine on iOS without
    // branching on the platform; Android has nothing to warm up.
    @UsedByGodot
    public void prepare() {
    }

    // --- impact ----------------------------------------------------------

    @UsedByGodot
    public void impact(int style, float intensity) {
        play(HapticsImpactType.fromStyle(style), intensity);
    }

    @UsedByGodot
    public void light() {
        Log.d(TAG, "called light()");
        play(HapticsImpactType.LIGHT, 1.0f);
    }

    @UsedByGodot
    public void medium() {
        Log.d(TAG, "called medium()");
        play(HapticsImpactType.MEDIUM, 1.0f);
    }

    @UsedByGodot
    public void heavy() {
        Log.d(TAG, "called heavy()");
        play(HapticsImpactType.HEAVY, 1.0f);
    }

    @UsedByGodot
    public void soft() {
        Log.d(TAG, "called soft()");
        play(HapticsImpactType.SOFT, 1.0f);
    }

    @UsedByGodot
    public void rigid() {
        Log.d(TAG, "called rigid()");
        play(HapticsImpactType.RIGID, 1.0f);
    }

    // --- selection -------------------------------------------------------

    @UsedByGodot
    public void selection() {
        if (vibrator == null || !vibrator.hasVibrator()) {
            return;
        }

        // EFFECT_TICK is the platform's own selection tick and is tuned per
        // device, so prefer it over a hand-rolled waveform where it exists.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            vibrator.vibrate(VibrationEffect.createPredefined(VibrationEffect.EFFECT_TICK));
        } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(15, 60));
        } else {
            vibratePre26(new long[] { 0, 15 }, -1);
        }
    }

    // --- notification ----------------------------------------------------

    @UsedByGodot
    public void notify_success() {
        play(HapticsNotificationType.SUCCESS, 1.0f);
    }

    @UsedByGodot
    public void notify_warning() {
        play(HapticsNotificationType.WARNING, 1.0f);
    }

    @UsedByGodot
    public void notify_error() {
        play(HapticsNotificationType.ERROR, 1.0f);
    }

    // --- custom patterns -------------------------------------------------

    // A custom waveform: segment i lasts timings[i] ms at amplitudes[i]
    // (0..255, 0 = silent gap). The counterpart of iOS play_ahap: the GDScript
    // autoload sends a whole rumble_steps() sequence here in one call, so its
    // timing does not depend on the frame rate. Replaces whatever is playing.
    @UsedByGodot
    public boolean waveform(int[] timings, int[] amplitudes) {
        if (vibrator == null || !vibrator.hasVibrator()) {
            return false;
        }
        if (timings == null || amplitudes == null || timings.length == 0
                || timings.length != amplitudes.length) {
            Log.w(TAG, "waveform: timings and amplitudes must be non-empty and the same length");
            return false;
        }

        long[] times = new long[timings.length];
        int[] amps = new int[amplitudes.length];
        boolean audible = false;
        for (int i = 0; i < timings.length; i++) {
            times[i] = Math.max(0, timings[i]);
            amps[i] = Math.max(0, Math.min(255, amplitudes[i]));
            audible |= amps[i] > 0 && times[i] > 0;
        }
        if (!audible) {
            return false;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            // Without amplitude control the platform plays any non-zero
            // amplitude at its default strength, which keeps the rhythm.
            vibrator.vibrate(VibrationEffect.createWaveform(times, amps, -1));
        } else {
            vibratePre26(onOffPattern(times, amps), -1);
        }
        return true;
    }

    @UsedByGodot
    public void stop_patterns() {
        if (vibrator != null) {
            vibrator.cancel();
        }
    }

    // Pre-26 patterns alternate off / on durations, starting with off.
    // Adjacent segments in the same state merge.
    private static long[] onOffPattern(long[] times, int[] amps) {
        java.util.ArrayList<Long> out = new java.util.ArrayList<>();
        boolean lastOn = false;
        for (int i = 0; i < times.length; i++) {
            boolean on = amps[i] > 0;
            if (!out.isEmpty() && on == lastOn) {
                out.set(out.size() - 1, out.get(out.size() - 1) + times[i]);
                continue;
            }
            if (out.isEmpty() && on) {
                out.add(0L);
            }
            out.add(times[i]);
            lastOn = on;
        }
        long[] pattern = new long[out.size()];
        for (int i = 0; i < pattern.length; i++) {
            pattern[i] = out.get(i);
        }
        return pattern;
    }
}

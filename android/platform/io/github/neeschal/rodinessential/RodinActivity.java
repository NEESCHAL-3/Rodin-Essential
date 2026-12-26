package io.github.neeschal.rodinessential;

import android.app.NativeActivity;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.window.BackEvent;
import android.window.OnBackAnimationCallback;
import android.window.OnBackInvokedCallback;
import android.window.OnBackInvokedDispatcher;

/** Android lifecycle, predictive back, and the stable native bridge entry points. */
public final class RodinActivity extends NativeActivity {
    static { System.loadLibrary("rodin_essential_host"); }

    public static int openGameMonitorAccess() {
        RodinActivity activity = current;
        if (activity == null) return 0;
        activity.runOnUiThread(() -> activity.startActivity(
                new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)));
        return 1;
    }

    private static RodinActivity current;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable refresh = this::refreshBack;
    private OnBackInvokedCallback callback;
    private boolean registered;
    private boolean resumed;

    private final RodinBluetoothPermission bluetoothPermission =
            new RodinBluetoothPermission(this, main);
    private final RodinAudioController audio =
            new RodinAudioController(this, main, bluetoothPermission);

    static RodinAudioController currentAudio() {
        RodinActivity activity = current;
        return activity == null ? null : activity.audio;
    }

    private static native boolean nativeInterceptBack();
    private static native void nativeBack(int phase, float progress, int edge);
    private static native void nativeOpenBypassSettings();

    @Override
    protected void onCreate(Bundle state) {
        current = this;
        super.onCreate(state);

        audio.register();

        if (Build.VERSION.SDK_INT >= 34) callback = new ProgressCallback();
        else if (Build.VERSION.SDK_INT >= 33) callback = () -> nativeBack(4, 1, 0);
        handleTileIntent(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        handleTileIntent(intent);
    }

    private void handleTileIntent(Intent intent) {
        if (intent != null && "android.service.quicksettings.action.QS_TILE_PREFERENCES"
                .equals(intent.getAction())) {
            nativeOpenBypassSettings();
        }
    }

    static boolean isAudioRestoreOwnerActive() {
        RodinActivity activity = current;

        return activity != null
                && !activity.isFinishing()
                && !activity.isDestroyed();
    }

    public static void refreshBackFromNative() {
        RodinActivity activity = current;
        if (activity != null) {
            activity.main.removeCallbacks(activity.refresh);
            activity.main.post(activity.refresh);
        }
    }

    private void refreshBack() {
        if (Build.VERSION.SDK_INT < 33 || callback == null) return;
        boolean wanted = resumed && nativeInterceptBack();
        if (wanted == registered) return;
        if (wanted) getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
            OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback);
        else getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(callback);
        registered = wanted;
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed = true;
        refreshBack();
    }

    @Override
    protected void onPause() {
        resumed = false;
        refreshBack();
        nativeBack(3, 0, 0);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        main.removeCallbacks(refresh);

        audio.close();
        if (current == this) current = null;
        super.onDestroy();
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        audio.onActivityResult(requestCode, resultCode);
    }

    @Override
    public void onRequestPermissionsResult(
            int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        bluetoothPermission.onResult(requestCode);
    }

    public static int audioPermissionGeneration() {
        return RodinBluetoothPermission.generation();
    }

    public static int audioBluetoothStatus() {
        RodinActivity activity = current;
        return activity == null ? 0 : activity.bluetoothPermission.status();
    }

    public static int requestAudioBluetoothPermission() {
        RodinActivity activity = current;
        return activity == null ? 0 : activity.bluetoothPermission.request();
    }

    // These static methods retain the Java names and descriptors used by JNI.
    public static String audioCompanionAssociationStatus() {
        return RodinAudioController.audioCompanionAssociationStatus();
    }

    public static int audioRequestCompanionAssociationStatus() {
        return RodinAudioController.audioRequestCompanionAssociationStatus();
    }

    public static int audioRequestCompanionAssociation() {
        return RodinAudioController.audioRequestCompanionAssociation();
    }

    public static String audioCompanionAssociationResult() {
        return RodinAudioController.audioCompanionAssociationResult();
    }

    public static String audioCompanionAssociationStatusResult() {
        return RodinAudioController.audioCompanionAssociationStatusResult();
    }

    public static int audioConnectionGeneration() {
        return RodinAudioController.audioConnectionGeneration();
    }

    public static String audioConnectedDeviceName() {
        return RodinAudioController.audioConnectedDeviceName();
    }

    public static String audioConnectedDeviceAddress() {
        return RodinAudioController.audioConnectedDeviceAddress();
    }

    public static int audioRefreshConnectedDevice() {
        return RodinAudioController.audioRefreshConnectedDevice();
    }

    public static String audioApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample) {
        return RodinAudioController.audioApplyCodecPreference(codecType, sampleRate, bitsPerSample);
    }

    public static int audioRequestApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample) {
        return RodinAudioController.audioRequestApplyCodecPreference(codecType, sampleRate, bitsPerSample);
    }

    public static int audioRequestApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality) {
        return RodinAudioController.audioRequestApplyCodecPreference(codecType, sampleRate, bitsPerSample, ldacQuality);
    }

    public static int audioCancelPendingCodecApply() {
        return RodinAudioController.audioCancelPendingCodecApply();
    }

    public static String audioApplyCodecResult() {
        return RodinAudioController.audioApplyCodecResult();
    }

    public static int audioRequestCodecDiagnostic() {
        return RodinAudioController.audioRequestCodecDiagnostic();
    }

    public static String audioCodecDiagnosticResult() {
        return RodinAudioController.audioCodecDiagnosticResult();
    }

    public static int audioRequestSavedProfile() {
        return RodinAudioController.audioRequestSavedProfile();
    }

    public static String audioSavedProfileQueryResult() {
        return RodinAudioController.audioSavedProfileQueryResult();
    }

    public static String audioSavedProfileResult() {
        return RodinAudioController.audioSavedProfileResult();
    }

    public static int audioRequestSaveDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int expectedConnectionGeneration) {
        return RodinAudioController.audioRequestSaveDeviceProfile(codecType, sampleRate, bitsPerSample, expectedConnectionGeneration);
    }

    public static int audioRequestSaveDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality, int expectedConnectionGeneration) {
        return RodinAudioController.audioRequestSaveDeviceProfile(codecType, sampleRate, bitsPerSample, ldacQuality, expectedConnectionGeneration);
    }

    public static String audioSaveDeviceProfileResult() {
        return RodinAudioController.audioSaveDeviceProfileResult();
    }

    public static int audioRequestSetAutoRestore(
            int expectedConnectionGeneration,
            boolean enabled,
            String expectedAddress) {
        return RodinAudioController.audioRequestSetAutoRestore(expectedConnectionGeneration, enabled, expectedAddress);
    }

    public static String audioAutoRestoreResult() {
        return RodinAudioController.audioAutoRestoreResult();
    }

    public static int audioRequestDeleteDeviceProfile(
            int expectedConnectionGeneration,
            String expectedAddress) {
        return RodinAudioController.audioRequestDeleteDeviceProfile(expectedConnectionGeneration, expectedAddress);
    }

    public static String audioDeleteDeviceProfileResult() {
        return RodinAudioController.audioDeleteDeviceProfileResult();
    }

    // Isolated API-34 class: older devices never instantiate progress callbacks.
    private static final class ProgressCallback implements OnBackAnimationCallback {
        private int edge;
        @Override public void onBackStarted(BackEvent event) {
            edge = event.getSwipeEdge();
            nativeBack(1, event.getProgress(), event.getSwipeEdge());
        }
        @Override public void onBackProgressed(BackEvent event) {
            nativeBack(2, event.getProgress(), event.getSwipeEdge());
        }
        @Override public void onBackCancelled() { nativeBack(3, 0, edge); }
        @Override public void onBackInvoked() { nativeBack(4, 1, edge); }
    }
}

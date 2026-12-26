package io.github.neeschal.rodinessential;

import android.Manifest;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothA2dp;
import android.bluetooth.BluetoothManager;
import android.bluetooth.BluetoothProfile;
import android.bluetooth.BluetoothDevice;
import android.content.Context;
import android.content.BroadcastReceiver;
import android.content.IntentFilter;
import java.util.List;
import android.content.pm.PackageManager;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;

/** NEESCHAL: a platform adapter, not a second UI toolkit. */
/** Owns the foreground A2DP proxy, codec operations, and companion flow. */
final class RodinAudioController {
    private final RodinActivity activity;
    private final Handler main;
    private final RodinBluetoothPermission bluetoothPermission;

    RodinAudioController(
            RodinActivity activity, Handler main, RodinBluetoothPermission bluetoothPermission) {
        this.activity = activity;
        this.main = main;
        this.bluetoothPermission = bluetoothPermission;
    }

    private BluetoothProfile audioA2dpProxy;
    private boolean audioA2dpRequested;
    private boolean audioReceiverRegistered;
    private final java.util.concurrent.atomic.AtomicInteger
        audioConnectionGeneration =
            new java.util.concurrent.atomic.AtomicInteger();

    private final BroadcastReceiver audioA2dpReceiver =
        new BroadcastReceiver() {
            @Override
            public void onReceive(Context context, Intent intent) {
                if (BluetoothAdapter.ACTION_STATE_CHANGED.equals(
                        intent.getAction())) {
                    int adapterState = intent.getIntExtra(
                        BluetoothAdapter.EXTRA_STATE,
                        BluetoothAdapter.ERROR
                    );

                    if (adapterState == BluetoothAdapter.STATE_OFF) {
                        clearAudioA2dpProxy();
                    } else if (adapterState == BluetoothAdapter.STATE_ON) {
                        audioRefreshConnectedDevice();
                    }
                    return;
                }

                if (!BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED.equals(
                        intent.getAction())) {
                    return;
                }

                int state = intent.getIntExtra(
                    BluetoothProfile.EXTRA_STATE,
                    BluetoothProfile.STATE_DISCONNECTED
                );

                int previousState = intent.getIntExtra(
                    BluetoothProfile.EXTRA_PREVIOUS_STATE,
                    -1
                );

                android.util.Log.d(
                    "RodinAudioHub",
                    "A2DP transition: previous="
                        + previousState + " current=" + state
                );

                if (previousState == state) {
                    android.util.Log.d(
                        "RodinAudioHub",
                        "Ignoring unchanged A2DP state"
                    );
                    return;
                }

                if (state == BluetoothProfile.STATE_CONNECTED ||
                        state == BluetoothProfile.STATE_DISCONNECTED) {
                    cancelAudioRestore();
                    audioConnectionGeneration.incrementAndGet();
                    audioApplyGeneration.incrementAndGet();
                    audioApplyResult = "DEVICE_CHANGED";
                    audioAppliedDeviceAddress = null;
                    audioAppliedConnectionGeneration = -1;
                    audioConnectedDeviceName = "";
                    audioCodecDiagnosticGeneration.incrementAndGet();
                    audioCodecDiagnosticResult = "NOT_REQUESTED";

                    if (audioA2dpProxy != null) {
                        refreshAudioA2dpDevice();
                    } else {
                        audioRefreshConnectedDevice();
                    }

                    if (state == BluetoothProfile.STATE_CONNECTED
                            && audioRestoreProcessedGeneration
                                != audioConnectionGeneration.get()
                            && audioRestoreManualGeneration
                                != audioConnectionGeneration.get()) {
                        audioRestoreDiscoveryGeneration =
                            audioConnectionGeneration.get();
                        audioRestoreDiscoveryAttempts = 0;

                        audioRestoreDiscoveryTask =
                            RodinAudioController.this::discoverAudioRestoreDevice;

                        main.postDelayed(
                            audioRestoreDiscoveryTask,
                            AUDIO_RESTORE_RETRY_DELAY_MS
                        );
                    }
                }
            }
        };
    private volatile String audioConnectedDeviceName = "";
    private volatile String audioCodecDiagnosticResult = "NOT_REQUESTED";
    private volatile String audioApplyResult = "NOT_REQUESTED";
    private final java.util.concurrent.atomic.AtomicInteger
        audioApplyGeneration =
            new java.util.concurrent.atomic.AtomicInteger();
    private String audioAppliedDeviceAddress;
    private int audioAppliedConnectionGeneration = -1;
    private volatile String audioSaveProfileResult = "NOT_REQUESTED";
    private final java.util.concurrent.atomic.AtomicInteger
        audioAutoRestoreGeneration =
            new java.util.concurrent.atomic.AtomicInteger();
    private volatile String audioAutoRestoreResult = "NOT_REQUESTED";

    private Runnable audioRestoreTask;
    private int audioRestoreConnectionGeneration = -1;
    private String audioRestoreDeviceAddress;
    private int audioRestoreRequestFailures;
    private int audioRestoreRequestsSent;
    private int audioRestoreVerificationAttempts;
    private boolean audioRestoreRequestSent;
    private boolean audioRestorePermanentFailure;
    private int audioRestoreProcessedGeneration = -1;
    private volatile int audioRestoreManualGeneration = -1;
    private Runnable audioRestoreDiscoveryTask;
    private int audioRestoreDiscoveryAttempts;
    private int audioRestoreDiscoveryGeneration = -1;
    private static final int AUDIO_RESTORE_DISCOVERY_MAX_ATTEMPTS = 5;
    private static final int AUDIO_RESTORE_MAX_ATTEMPTS = 5;
    private static final long AUDIO_RESTORE_RETRY_DELAY_MS = 1200;

    private volatile String audioDeleteProfileResult = "NOT_REQUESTED";
    private final java.util.concurrent.atomic.AtomicInteger
        audioDeleteProfileGeneration =
            new java.util.concurrent.atomic.AtomicInteger();
    private final java.util.concurrent.atomic.AtomicInteger
        audioSaveProfileGeneration =
            new java.util.concurrent.atomic.AtomicInteger();
    private volatile String audioSavedProfileQueryResult = "NOT_REQUESTED";
    private final java.util.concurrent.atomic.AtomicInteger
        audioSavedProfileGeneration =
            new java.util.concurrent.atomic.AtomicInteger();

    private volatile String audioCompanionStatusResult = "NOT_REQUESTED";
    private static final int AUDIO_COMPANION_REQUEST_CODE = 4108;
    private volatile String audioCompanionAssociationResult = "NOT_REQUESTED";
    private String audioCompanionRequestedAddress;
    private Runnable audioCompanionConfirmationTimeout;

    private final java.util.concurrent.atomic.AtomicInteger
        audioCompanionAssociationGeneration =
            new java.util.concurrent.atomic.AtomicInteger();


    private final java.util.concurrent.atomic.AtomicInteger
        audioCompanionStatusGeneration =
            new java.util.concurrent.atomic.AtomicInteger();

    private final java.util.concurrent.atomic.AtomicInteger audioCodecDiagnosticGeneration = new java.util.concurrent.atomic.AtomicInteger();


    private int audioA2dpGeneration;

    private BluetoothProfile.ServiceListener createAudioA2dpListener(
            final int generation) {
        return new BluetoothProfile.ServiceListener() {
            @Override
            public void onServiceConnected(
                    int profile, BluetoothProfile proxy) {
                if (profile != BluetoothProfile.A2DP) return;

                BluetoothAdapter adapter = null;
                boolean accept = false;

                try {
                    BluetoothManager manager =
                        (BluetoothManager) activity.getSystemService(
                            Context.BLUETOOTH_SERVICE
                        );
                    adapter = manager != null
                        ? manager.getAdapter()
                        : null;

                    accept =
                        generation == audioA2dpGeneration &&
                        !activity.isFinishing() &&
                        !activity.isDestroyed() &&
                        activity.checkSelfPermission(
                            Manifest.permission.BLUETOOTH_CONNECT
                        ) == PackageManager.PERMISSION_GRANTED &&
                        adapter != null &&
                        adapter.isEnabled();

                } catch (RuntimeException exception) {
                    accept = false;
                }

                if (!accept) {
                    if (adapter != null) {
                        try {
                            adapter.closeProfileProxy(
                                BluetoothProfile.A2DP, proxy
                            );
                        } catch (RuntimeException exception) {
                            // Service may already be unavailable.
                        }
                    }
                    return;
                }

                audioA2dpProxy = proxy;
                main.removeCallbacks(audioA2dpRecovery);
                refreshAudioA2dpDevice();
            }

            @Override
            public void onServiceDisconnected(int profile) {
                if (profile != BluetoothProfile.A2DP) return;
                if (generation != audioA2dpGeneration) return;

                cancelAudioRestore();
                audioA2dpGeneration++;
                audioConnectionGeneration.incrementAndGet();
                audioApplyGeneration.incrementAndGet();
                audioApplyResult = "DEVICE_CHANGED";
                audioAppliedDeviceAddress = null;
                audioAppliedConnectionGeneration = -1;
                invalidateAudioCompanionRequestForDeviceChange();
                audioA2dpProxy = null;
                audioActiveDevice = null;
                audioConnectedDeviceName = "";
                audioCodecDiagnosticGeneration.incrementAndGet();
                audioCodecDiagnosticResult = "NOT_REQUESTED";
                audioSavedProfileGeneration.incrementAndGet();
                audioSavedProfileQueryResult = "NOT_REQUESTED";
                audioSaveProfileGeneration.incrementAndGet();
                audioSaveProfileResult = "DEVICE_CHANGED";
                audioDeleteProfileGeneration.incrementAndGet();
                audioDeleteProfileResult = "DEVICE_CHANGED";
                audioA2dpRequested = false;

                main.removeCallbacks(audioA2dpRecovery);

                if (activity.isFinishing() || activity.isDestroyed()) return;

                try {
                    BluetoothManager manager =
                        (BluetoothManager) activity.getSystemService(
                            Context.BLUETOOTH_SERVICE
                        );

                    BluetoothAdapter adapter =
                        manager != null ? manager.getAdapter() : null;

                    if (adapter != null && adapter.isEnabled()) {
                        main.postDelayed(audioA2dpRecovery, 1000);
                    }
                } catch (RuntimeException exception) {
                    // Bluetooth service is unavailable.
                }
            }
        };
    }

    private boolean isAudioRestoreConfigurationActive(
            int codec, int sampleRate, int bits, int ldacQuality) {
        String diagnostic = readAudioCodecStatusDiagnostic();

        if (!diagnostic.startsWith("OK;")) return false;

        int actualCodec = -1;
        int actualRate = -1;
        int actualBits = -1;
        long actualCodecSpecific1 = -1;

        for (String part : diagnostic.split(";")) {
            try {
                if (part.startsWith("codec=")) {
                    actualCodec = Integer.parseInt(part.substring(6));
                } else if (part.startsWith("sampleRate=")) {
                    actualRate = Integer.parseInt(part.substring(11));
                } else if (part.startsWith("bits=")) {
                    actualBits = Integer.parseInt(part.substring(5));
                } else if (part.startsWith("codecSpecific1=")) {
                    actualCodecSpecific1 =
                        Long.parseLong(part.substring(15));
                }
            } catch (NumberFormatException exception) {
                return false;
            }
        }

        return actualCodec == codec
            && actualRate == sampleRate
            && actualBits == bits
            && (ldacQuality == -1
                || (codec == 4
                    && actualCodecSpecific1 == ldacQuality));
    }

    private boolean isAudioRestoreRetryableError(String result) {
        return "A2DP_UNAVAILABLE".equals(result)
            || "DEVICE_UNAVAILABLE".equals(result)
            || "CODEC_STATUS_UNAVAILABLE".equals(result)
            || "CODEC_CONFIG_UNAVAILABLE".equals(result)
            || "CAPABILITIES_UNAVAILABLE".equals(result);
    }

    private boolean requestAudioRestoreConfiguration(
            int codec, int sampleRate, int bits, int ldacQuality) {
        if (audioRestoreRequestSent) return false;

        String result = applyAudioCodecPreference(
            codec, sampleRate, bits, ldacQuality);

        if (!"REQUEST_SENT".equals(result)) {
            android.util.Log.w(
                "RodinAudioHub",
                "Auto Restore request failed: " + result
            );

            audioRestorePermanentFailure =
                !isAudioRestoreRetryableError(result);

            return false;
        }

        audioRestoreRequestSent = true;

        android.util.Log.i(
            "RodinAudioHub",
            "Auto Restore codec preference requested"
        );

        return true;
    }

    private void runAudioRestore() {
        audioRestoreTask = null;

        final int generation = audioConnectionGeneration.get();

        if (generation != audioRestoreConnectionGeneration
                || generation == audioRestoreManualGeneration
                || audioRestoreDeviceAddress == null
                || audioActiveDevice == null
                || audioA2dpProxy == null
                || activity.isFinishing()
                || activity.isDestroyed()) {
            return;
        }

        final String address = audioActiveDevice.getAddress();

        if (!audioRestoreDeviceAddress.equalsIgnoreCase(address)) {
            cancelAudioRestore();
            return;
        }

        try {
            java.lang.reflect.Method activeMethod =
                audioA2dpProxy.getClass().getDeclaredMethod(
                    "getActiveDevice"
                );

            Object active = activeMethod.invoke(audioA2dpProxy);

            if (!(active instanceof BluetoothDevice)
                    || !audioActiveDevice.equals(active)) {
                cancelAudioRestore();
                return;
            }
        } catch (ReflectiveOperationException |
                 SecurityException exception) {
            cancelAudioRestore();
            return;
        }

        org.json.JSONObject profile =
            AudioProfileStore.load(activity, address);

        if (profile == null
                || !profile.optBoolean("autoRestore", false)) {
            cancelAudioRestore();
            return;
        }

        final int codec = profile.optInt("codec", -1);
        final int sampleRate = profile.optInt("sampleRate", -1);
        final int bits = profile.optInt("bits", -1);
        final int ldacQuality =
            profile.optInt("version", 1) == 2
                ? profile.optInt("ldacQuality", -1)
                : -1;

        if (codec < 0 || sampleRate <= 0 || bits <= 0) {
            android.util.Log.w(
                "RodinAudioHub",
                "Auto Restore profile contains invalid values"
            );
            cancelAudioRestore();
            return;
        }

        if (isAudioRestoreConfigurationActive(
                codec, sampleRate, bits, ldacQuality)) {
            android.util.Log.i(
                "RodinAudioHub",
                "Auto Restore verified successfully"
            );
            cancelAudioRestore();
            return;
        }

        if (!audioRestoreRequestSent) {
            if (!requestAudioRestoreConfiguration(
                    codec, sampleRate, bits, ldacQuality)) {
                if (audioRestorePermanentFailure) {
                    android.util.Log.w(
                        "RodinAudioHub",
                        "Auto Restore stopped: permanent request failure"
                    );
                    cancelAudioRestore();
                    return;
                }

                audioRestoreRequestFailures++;

                if (audioRestoreRequestFailures
                        >= AUDIO_RESTORE_MAX_ATTEMPTS) {
                    android.util.Log.w(
                        "RodinAudioHub",
                        "Auto Restore request retries exhausted"
                    );
                    cancelAudioRestore();
                    return;
                }

                audioRestoreTask = this::runAudioRestore;
                main.postDelayed(
                    audioRestoreTask,
                    AUDIO_RESTORE_RETRY_DELAY_MS
                );
                return;
            }

            audioRestoreRequestsSent++;
            audioRestoreRequestFailures = 0;
            audioRestoreVerificationAttempts = 0;
        }

        audioRestoreVerificationAttempts++;

        if (audioRestoreVerificationAttempts >= 3) {
            if (audioRestoreRequestsSent >= 2) {
                android.util.Log.w(
                    "RodinAudioHub",
                    "Auto Restore could not verify codec negotiation"
                );
                cancelAudioRestore();
                return;
            }

            android.util.Log.w(
                "RodinAudioHub",
                "Auto Restore negotiation not verified; retrying request"
            );
            audioRestoreRequestSent = false;
            audioRestoreVerificationAttempts = 0;
        }

        audioRestoreTask = this::runAudioRestore;
        main.postDelayed(
            audioRestoreTask,
            AUDIO_RESTORE_RETRY_DELAY_MS
        );
    }

    private void scheduleAudioRestore() {
        if (activity.isFinishing() || activity.isDestroyed()) return;
        if (audioA2dpProxy == null || audioActiveDevice == null) return;

        final int generation = audioConnectionGeneration.get();

        if (audioRestoreManualGeneration == generation
                || audioRestoreProcessedGeneration == generation) {
            return;
        }

        final String address = audioActiveDevice.getAddress();
        if (address == null
                || !BluetoothAdapter.checkBluetoothAddress(address)) {
            return;
        }

        try {
            java.lang.reflect.Method activeMethod =
                audioA2dpProxy.getClass().getDeclaredMethod(
                    "getActiveDevice"
                );

            Object active = activeMethod.invoke(audioA2dpProxy);

            if (!(active instanceof BluetoothDevice)
                    || !audioActiveDevice.equals(active)) {
                return;
            }
        } catch (ReflectiveOperationException |
                 SecurityException exception) {
            return;
        }

        if (audioRestoreConnectionGeneration == generation
                && address.equalsIgnoreCase(audioRestoreDeviceAddress)) {
            return;
        }

        org.json.JSONObject profile =
            AudioProfileStore.load(activity, address);

        if (profile == null
                || !profile.optBoolean("autoRestore", false)) {
            return;
        }

        cancelAudioRestore();

        audioRestoreProcessedGeneration = generation;
        audioRestoreConnectionGeneration = generation;
        audioRestoreDeviceAddress = address;
        audioRestoreRequestFailures = 0;
        audioRestoreRequestsSent = 0;
        audioRestoreVerificationAttempts = 0;
        audioRestoreRequestSent = false;

        android.util.Log.i(
            "RodinAudioHub",
            "Auto Restore scheduled for connected A2DP device"
        );

        audioRestoreTask = this::runAudioRestore;
        main.postDelayed(
            audioRestoreTask,
            AUDIO_RESTORE_RETRY_DELAY_MS
        );
    }

    private void discoverAudioRestoreDevice() {
        audioRestoreDiscoveryTask = null;

        if (activity.isFinishing() || activity.isDestroyed()) {
            return;
        }

        final int generation = audioConnectionGeneration.get();

        if (generation != audioRestoreDiscoveryGeneration
                || generation == audioRestoreManualGeneration
                || generation == audioRestoreProcessedGeneration) {
            return;
        }

        if (audioA2dpProxy != null) {
            refreshAudioA2dpDevice(false);

            if (audioRestoreProcessedGeneration == generation) {
                return;
            }
        }

        audioRestoreDiscoveryAttempts++;

        if (audioRestoreDiscoveryAttempts
                >= AUDIO_RESTORE_DISCOVERY_MAX_ATTEMPTS) {
            android.util.Log.w(
                "RodinAudioHub",
                "Auto Restore discovery timed out"
            );
            return;
        }

        audioRestoreDiscoveryTask = this::discoverAudioRestoreDevice;

        main.postDelayed(
            audioRestoreDiscoveryTask,
            AUDIO_RESTORE_RETRY_DELAY_MS
        );
    }

    private void cancelAudioRestore() {
        if (audioRestoreTask != null) {
            main.removeCallbacks(audioRestoreTask);
            audioRestoreTask = null;
        }

        if (audioRestoreDiscoveryTask != null) {
            main.removeCallbacks(audioRestoreDiscoveryTask);
            audioRestoreDiscoveryTask = null;
        }

        audioRestoreDiscoveryAttempts = 0;
        audioRestoreDiscoveryGeneration = -1;
        audioRestoreConnectionGeneration = -1;
        audioRestoreDeviceAddress = null;
        audioRestoreRequestFailures = 0;
        audioRestoreRequestsSent = 0;
        audioRestoreVerificationAttempts = 0;
        audioRestoreRequestSent = false;
        audioRestorePermanentFailure = false;
    }

    private void clearAudioA2dpProxy() {
        cancelAudioRestore();
        main.removeCallbacks(audioA2dpRecovery);
        invalidateAudioCompanionRequestForDeviceChange();
        audioA2dpGeneration++;
        audioConnectionGeneration.incrementAndGet();
        audioApplyGeneration.incrementAndGet();
        audioApplyResult = "DEVICE_CHANGED";
        audioAppliedDeviceAddress = null;
        audioAppliedConnectionGeneration = -1;

        BluetoothProfile proxy = audioA2dpProxy;
        audioA2dpProxy = null;
        audioA2dpRequested = false;
        audioActiveDevice = null;
        audioConnectedDeviceName = "";
        audioCodecDiagnosticGeneration.incrementAndGet();
        audioCodecDiagnosticResult = "NOT_REQUESTED";
        audioSavedProfileGeneration.incrementAndGet();
        audioSavedProfileQueryResult = "NOT_REQUESTED";
        audioSaveProfileGeneration.incrementAndGet();
        audioSaveProfileResult = "DEVICE_CHANGED";
        audioDeleteProfileGeneration.incrementAndGet();
        audioDeleteProfileResult = "DEVICE_CHANGED";

        if (proxy == null) return;

        try {
            BluetoothManager manager =
                (BluetoothManager) activity.getSystemService(
                    Context.BLUETOOTH_SERVICE
                );

            BluetoothAdapter adapter =
                manager != null ? manager.getAdapter() : null;

            if (adapter != null) {
                adapter.closeProfileProxy(
                    BluetoothProfile.A2DP, proxy
                );
            }
        } catch (RuntimeException exception) {
            // Bluetooth service may already be shutting down.
        }
    }

    private final Runnable audioA2dpRecovery = this::recoverAudioA2dp;

    private void recoverAudioA2dp() {
        if (activity.isFinishing() || activity.isDestroyed()) return;
        if (audioA2dpProxy != null || audioA2dpRequested) return;

        audioRefreshConnectedDevice();
    }


    void register() {
        IntentFilter audioFilter = new IntentFilter(
            BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED
        );
        audioFilter.addAction(BluetoothAdapter.ACTION_STATE_CHANGED);

        if (Build.VERSION.SDK_INT >= 33) {
            activity.registerReceiver(
                audioA2dpReceiver,
                audioFilter,
                Context.RECEIVER_EXPORTED
            );
        } else {
            activity.registerReceiver(audioA2dpReceiver, audioFilter);
        }
        audioReceiverRegistered = true;

    }

    void close() {
        main.removeCallbacks(audioA2dpRecovery);
        audioCodecDiagnosticGeneration.incrementAndGet();
        audioCodecDiagnosticResult = "ACTIVITY_UNAVAILABLE";
        audioSavedProfileGeneration.incrementAndGet();
        audioSavedProfileQueryResult = "ACTIVITY_UNAVAILABLE";
        audioSaveProfileGeneration.incrementAndGet();
        audioSaveProfileResult = "ACTIVITY_UNAVAILABLE";
        audioDeleteProfileGeneration.incrementAndGet();
        audioDeleteProfileResult = "ACTIVITY_UNAVAILABLE";

        bluetoothPermission.clearPending();
        audioCompanionStatusGeneration.incrementAndGet();
        audioCompanionStatusResult = "ACTIVITY_UNAVAILABLE";
        audioCompanionAssociationGeneration.incrementAndGet();
        audioCompanionRequestedAddress = null;
        if (audioCompanionConfirmationTimeout != null) {
            main.removeCallbacks(audioCompanionConfirmationTimeout);
            audioCompanionConfirmationTimeout = null;
        }
        audioCompanionAssociationResult = "ACTIVITY_UNAVAILABLE";

        if (audioReceiverRegistered) {
            activity.unregisterReceiver(audioA2dpReceiver);
            audioReceiverRegistered = false;
        }

        clearAudioA2dpProxy();

    }

    void onActivityResult(int requestCode, int resultCode) {
        if (requestCode != AUDIO_COMPANION_REQUEST_CODE) return;

        String requestedAddress = audioCompanionRequestedAddress;

        if (requestedAddress == null) {
            return;
        }

        if ("ASSOCIATED".equals(audioCompanionAssociationResult)) {
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;
            return;
        }

        if (resultCode != android.app.Activity.RESULT_OK) {
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;

            if (audioCompanionConfirmationTimeout != null) {
                main.removeCallbacks(audioCompanionConfirmationTimeout);
                audioCompanionConfirmationTimeout = null;
            }

            audioCompanionAssociationResult = "CANCELLED";
            return;
        }

        android.companion.CompanionDeviceManager manager =
            (android.companion.CompanionDeviceManager)
                activity.getSystemService(Context.COMPANION_DEVICE_SERVICE);

        if (manager == null) {
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;
            audioCompanionAssociationResult = "CDM_UNAVAILABLE";
            return;
        }

        try {
            boolean associated = false;

            for (android.companion.AssociationInfo association
                    : manager.getMyAssociations()) {
                android.net.MacAddress address =
                    association.getDeviceMacAddress();

                if (address != null &&
                        address.toString().equalsIgnoreCase(
                            requestedAddress)) {
                    associated = true;
                    break;
                }
            }

            if (associated) {
                audioCompanionAssociationGeneration.incrementAndGet();
                audioCompanionRequestedAddress = null;
                audioCompanionAssociationResult = "ASSOCIATED";
                audioCompanionStatusGeneration.incrementAndGet();
                audioCompanionStatusResult = "ASSOCIATED";
                registerAudioPresenceIfEnabled(requestedAddress);
            } else {
                // Allow Android to finish creating the association.
                audioCompanionAssociationResult = "AWAITING_CONFIRMATION";
                audioCompanionStatusResult = "NOT_REQUESTED";

                final int generation =
                    audioCompanionAssociationGeneration.get();
                final String expectedAddress = requestedAddress;

                if (audioCompanionConfirmationTimeout != null) {
                    main.removeCallbacks(audioCompanionConfirmationTimeout);
                }

                audioCompanionConfirmationTimeout = () -> {
                    if (RodinActivity.currentAudio() != this || activity.isFinishing() || activity.isDestroyed() ||
                            generation !=
                                audioCompanionAssociationGeneration.get() ||
                            !expectedAddress.equalsIgnoreCase(
                                audioCompanionRequestedAddress == null
                                    ? "" : audioCompanionRequestedAddress)) {
                        return;
                    }

                    boolean confirmed = false;

                    try {
                        android.companion.CompanionDeviceManager cdm =
                            (android.companion.CompanionDeviceManager)
                                activity.getSystemService(
                                    Context.COMPANION_DEVICE_SERVICE);

                        if (cdm != null) {
                            for (android.companion.AssociationInfo info
                                    : cdm.getMyAssociations()) {
                                android.net.MacAddress mac =
                                    info.getDeviceMacAddress();

                                if (mac != null &&
                                        expectedAddress.equalsIgnoreCase(
                                            mac.toString())) {
                                    confirmed = true;
                                    break;
                                }
                            }
                        }
                    } catch (RuntimeException exception) {
                        audioCompanionAssociationResult = "CDM_ERROR";
                    }

                    if (confirmed) {
                        audioCompanionAssociationResult = "ASSOCIATED";
                        audioCompanionStatusGeneration.incrementAndGet();
                        audioCompanionStatusResult = "ASSOCIATED";
                        registerAudioPresenceIfEnabled(requestedAddress);
                    } else if (!"CDM_ERROR".equals(
                            audioCompanionAssociationResult)) {
                        audioCompanionAssociationResult = "NOT_CONFIRMED";
                        audioCompanionStatusResult = "NOT_REQUESTED";
                    }

                    audioCompanionAssociationGeneration.incrementAndGet();
                    audioCompanionRequestedAddress = null;
                    audioCompanionConfirmationTimeout = null;
                };

                if (!main.postDelayed(
                        audioCompanionConfirmationTimeout, 5000L)) {
                    audioCompanionAssociationGeneration.incrementAndGet();
                    audioCompanionRequestedAddress = null;
                    audioCompanionConfirmationTimeout = null;
                    audioCompanionAssociationResult = "POST_FAILED";
                }
            }

        } catch (RuntimeException exception) {
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;
            audioCompanionAssociationResult = "CDM_ERROR";
        }
    }

    /**
     * Read-only Companion Device Manager association status
     * for the currently selected A2DP device.
     */
    static String audioCompanionAssociationStatus() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null ||
                owner.activity.isFinishing() ||
                owner.activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (owner.activity.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        BluetoothDevice device = owner.audioActiveDevice;
        if (device == null) return "DEVICE_UNAVAILABLE";

        android.companion.CompanionDeviceManager manager =
            (android.companion.CompanionDeviceManager)
                owner.activity.getSystemService(Context.COMPANION_DEVICE_SERVICE);

        if (manager == null) return "CDM_UNAVAILABLE";

        try {
            String address = device.getAddress();

            for (android.companion.AssociationInfo association
                    : manager.getMyAssociations()) {
                android.net.MacAddress associatedAddress =
                    association.getDeviceMacAddress();

                if (associatedAddress != null &&
                        associatedAddress.toString()
                            .equalsIgnoreCase(address)) {
                    return "ASSOCIATED";
                }
            }

            return "NOT_ASSOCIATED";

        } catch (SecurityException exception) {
            return "CDM_ERROR";
        } catch (RuntimeException exception) {
            return "CDM_ERROR";
        }
    }


    /**
     * Request a read-only CDM association check on Android's main thread.
     */
    static int audioRequestCompanionAssociationStatus() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null ||
                owner.activity.isFinishing() ||
                owner.activity.isDestroyed()) {
            return 0;
        }

        final int generation =
            owner.audioCompanionStatusGeneration.incrementAndGet();

        owner.audioCompanionStatusResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio() ||
                    owner.activity.isFinishing() ||
                    owner.activity.isDestroyed() ||
                    generation !=
                        owner.audioCompanionStatusGeneration.get()) {
                return;
            }

            owner.audioCompanionStatusResult =
                audioCompanionAssociationStatus();
        });

        if (!posted) {
            owner.audioCompanionStatusResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }


    /**
     * Starts Android's official companion-device association flow.
     * Must be called on the Android main thread after user interaction.
     */
    private String requestCompanionAssociationOnMain() {
        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (audioCompanionRequestedAddress != null) {
            return "ALREADY_PENDING";
        }

        String status = audioCompanionAssociationStatus();
        if (!"NOT_ASSOCIATED".equals(status)) {
            return status;
        }

        BluetoothDevice device = audioActiveDevice;
        if (device == null) return "DEVICE_UNAVAILABLE";

        BluetoothProfile proxy = audioA2dpProxy;
        if (proxy == null) return "A2DP_UNAVAILABLE";

        try {
            java.lang.reflect.Method activeMethod = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = activeMethod.invoke(proxy);

            if (!(active instanceof BluetoothDevice) ||
                    !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }
        } catch (ReflectiveOperationException |
                 SecurityException exception) {
            return "ACTIVE_DEVICE_UNVERIFIED";
        }

        android.companion.CompanionDeviceManager manager =
            (android.companion.CompanionDeviceManager)
                activity.getSystemService(Context.COMPANION_DEVICE_SERVICE);

        if (manager == null) return "CDM_UNAVAILABLE";

        final String address;

        try {
            address = device.getAddress();

            android.companion.BluetoothDeviceFilter filter =
                new android.companion.BluetoothDeviceFilter.Builder()
                    .setAddress(address)
                    .build();

            android.companion.AssociationRequest request =
                new android.companion.AssociationRequest.Builder()
                    .addDeviceFilter(filter)
                    .setSingleDevice(true)
                    .build();

            if (audioCompanionConfirmationTimeout != null) {
                main.removeCallbacks(audioCompanionConfirmationTimeout);
                audioCompanionConfirmationTimeout = null;
            }

            final int requestGeneration =
                audioCompanionAssociationGeneration.incrementAndGet();

            audioCompanionRequestedAddress = address;
            audioCompanionAssociationResult = "REQUEST_STARTED";

            manager.associate(
                request,
                activity.getMainExecutor(),
                new android.companion.CompanionDeviceManager.Callback() {
                    private boolean isCurrentRequest() {
                        return RodinActivity.currentAudio() == RodinAudioController.this &&
                            !activity.isFinishing() &&
                            !activity.isDestroyed() &&
                            requestGeneration ==
                                audioCompanionAssociationGeneration.get() &&
                            address.equalsIgnoreCase(
                                audioCompanionRequestedAddress == null
                                    ? ""
                                    : audioCompanionRequestedAddress
                            );
                    }

                    @Override
                    public void onAssociationPending(
                            android.content.IntentSender intentSender) {
                        if (!isCurrentRequest()) return;

                        try {
                            activity.startIntentSenderForResult(
                                intentSender,
                                AUDIO_COMPANION_REQUEST_CODE,
                                null,
                                0,
                                0,
                                0
                            );
                            audioCompanionAssociationResult =
                                "WAITING_FOR_USER";
                        } catch (android.content.IntentSender
                                .SendIntentException exception) {
                            audioCompanionAssociationGeneration
                                .incrementAndGet();
                            audioCompanionRequestedAddress = null;
                            audioCompanionAssociationResult =
                                "LAUNCH_FAILED";
                        }
                    }

                    @Override
                    public void onAssociationCreated(
                            android.companion.AssociationInfo association) {
                        if (!isCurrentRequest()) return;

                        String requestedAddress =
                            audioCompanionRequestedAddress;

                        if (requestedAddress == null ||
                                association == null) {
                            invalidateAudioCompanionRequestForDeviceChange();
                            return;
                        }

                        android.net.MacAddress associatedAddress =
                            association.getDeviceMacAddress();

                        if (associatedAddress == null ||
                                !associatedAddress.toString()
                                    .equalsIgnoreCase(requestedAddress)) {
                            invalidateAudioCompanionRequestForDeviceChange();
                            audioCompanionAssociationResult =
                                "DEVICE_MISMATCH";
                            return;
                        }

                        audioCompanionAssociationResult = "ASSOCIATED";
                        audioCompanionStatusGeneration.incrementAndGet();
                        audioCompanionStatusResult = "ASSOCIATED";
                        registerAudioPresenceIfEnabled(requestedAddress);

                        // Complete this request and reject late callbacks.
                        if (audioCompanionConfirmationTimeout != null) {
                            main.removeCallbacks(
                                audioCompanionConfirmationTimeout);
                            audioCompanionConfirmationTimeout = null;
                        }
                        audioCompanionAssociationGeneration.incrementAndGet();
                        audioCompanionRequestedAddress = null;
                    }

                    @Override
                    public void onFailure(
                            CharSequence error) {
                        if (!isCurrentRequest()) return;
                        audioCompanionAssociationGeneration.incrementAndGet();
                        audioCompanionRequestedAddress = null;
                        audioCompanionAssociationResult =
                            "ASSOCIATION_FAILED";
                    }
                }
            );

            return "REQUEST_STARTED";

        } catch (SecurityException exception) {
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;
            audioCompanionAssociationResult = "PERMISSION_REQUIRED";
            return "PERMISSION_REQUIRED";
        } catch (RuntimeException exception) {
            android.util.Log.e(
                "RodinAudioHub",
                "CDM association request failed",
                exception
            );
            audioCompanionAssociationGeneration.incrementAndGet();
            audioCompanionRequestedAddress = null;
            audioCompanionAssociationResult = "CDM_ERROR";
            return "CDM_ERROR";
        }
    }

    /**
     * Starts the official CDM authorization flow on Android's main thread.
     * This method only schedules the request; it does not grant access.
     */
    static int audioRequestCompanionAssociation() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null ||
                owner.activity.isFinishing() ||
                owner.activity.isDestroyed()) {
            return 0;
        }

        // Reserve the request before posting to prevent duplicate calls.
        final int generation;

        synchronized (owner.audioCompanionAssociationGeneration) {
            String state = owner.audioCompanionAssociationResult;

            if ("PENDING".equals(state) ||
                    "REQUEST_STARTED".equals(state) ||
                    "WAITING_FOR_USER".equals(state) ||
                    "AWAITING_CONFIRMATION".equals(state)) {
                return 0;
            }

            owner.audioCompanionAssociationResult = "PENDING";
            generation =
                owner.audioCompanionAssociationGeneration.incrementAndGet();
        }

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio() ||
                    owner.activity.isFinishing() ||
                    owner.activity.isDestroyed()) {
                owner.audioCompanionAssociationResult =
                    "ACTIVITY_UNAVAILABLE";
                return;
            }

            if (generation !=
                    owner.audioCompanionAssociationGeneration.get() ||
                    !"PENDING".equals(
                        owner.audioCompanionAssociationResult)) {
                return;
            }

            String result =
                owner.requestCompanionAssociationOnMain();

            // Do not overwrite a newer Android callback result.
            if ("PENDING".equals(
                    owner.audioCompanionAssociationResult)) {
                owner.audioCompanionAssociationResult = result;
            }
        });

        if (!posted) {
            owner.audioCompanionAssociationResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    /** Latest result of the user-initiated CDM authorization flow. */
    static String audioCompanionAssociationResult() {
        RodinAudioController owner = RodinActivity.currentAudio();

        return owner != null
            ? owner.audioCompanionAssociationResult
            : "ACTIVITY_UNAVAILABLE";
    }


    /** Latest read-only CDM association result. */
    static String audioCompanionAssociationStatusResult() {
        RodinAudioController owner = RodinActivity.currentAudio();
        return owner != null
            ? owner.audioCompanionStatusResult
            : "ACTIVITY_UNAVAILABLE";
    }

    static int audioConnectionGeneration() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()) {
            return -1;
        }

        return owner.audioConnectionGeneration.get();
    }

    static String audioConnectedDeviceName() {
        RodinAudioController owner = RodinActivity.currentAudio();
        if (owner == null) return "";
        return owner.audioConnectedDeviceName;
    }

    static String audioConnectedDeviceAddress() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()
                || owner.activity.checkSelfPermission(
                    Manifest.permission.BLUETOOTH_CONNECT)
                    != PackageManager.PERMISSION_GRANTED) {
            return "";
        }

        BluetoothDevice device = owner.audioActiveDevice;
        if (device == null) return "";

        String address = device.getAddress();

        return address != null
                && android.bluetooth.BluetoothAdapter
                    .checkBluetoothAddress(address)
            ? address
            : "";
    }

    static int audioRefreshConnectedDevice() {
        RodinAudioController owner = RodinActivity.currentAudio();
        if (owner == null) return 0;

        owner.audioConnectedDeviceName = "";

        owner.main.post(() -> {
            if (owner.activity.isFinishing() || owner.activity.isDestroyed()) return;

            if (owner.activity.checkSelfPermission(
                    Manifest.permission.BLUETOOTH_CONNECT)
                    != PackageManager.PERMISSION_GRANTED) {
                owner.audioConnectedDeviceName = "";
                return;
            }

            BluetoothManager manager =
                (BluetoothManager) owner.activity.getSystemService(
                    Context.BLUETOOTH_SERVICE);

            if (manager == null || manager.getAdapter() == null) return;

            BluetoothAdapter adapter = manager.getAdapter();

            if (!adapter.isEnabled()) {
                owner.audioConnectedDeviceName = "";
                return;
            }

            if (owner.audioA2dpProxy != null) {
                owner.refreshAudioA2dpDevice();
                return;
            }

            if (!owner.audioA2dpRequested) {
                try {
                    final int generation =
                        ++owner.audioA2dpGeneration;

                    owner.audioA2dpRequested = adapter.getProfileProxy(
                        owner.activity,
                        owner.createAudioA2dpListener(generation),
                        BluetoothProfile.A2DP
                    );
                } catch (SecurityException exception) {
                    owner.audioA2dpRequested = false;
                    owner.audioConnectedDeviceName = "";
                }
            }
        });

        return 1;
    }

    private BluetoothDevice audioActiveDevice;

    private void invalidateAudioCompanionRequestForDeviceChange() {
        if (audioCompanionRequestedAddress == null) return;

        audioCompanionAssociationGeneration.incrementAndGet();
        audioCompanionRequestedAddress = null;

        if (audioCompanionConfirmationTimeout != null) {
            main.removeCallbacks(audioCompanionConfirmationTimeout);
            audioCompanionConfirmationTimeout = null;
        }

        audioCompanionAssociationResult = "DEVICE_CHANGED";
    }

    private void invalidateAudioPendingOperations() {
        audioCodecDiagnosticGeneration.incrementAndGet();
        audioCodecDiagnosticResult = "NOT_REQUESTED";
        audioSavedProfileGeneration.incrementAndGet();
        audioSavedProfileQueryResult = "NOT_REQUESTED";
        audioSaveProfileGeneration.incrementAndGet();
        audioSaveProfileResult = "DEVICE_CHANGED";
        audioDeleteProfileGeneration.incrementAndGet();
        audioDeleteProfileResult = "DEVICE_CHANGED";
    }

    private void refreshAudioA2dpDevice() {
        refreshAudioA2dpDevice(true);
    }

    private void refreshAudioA2dpDevice(
            boolean invalidatePendingOperations) {
        final BluetoothDevice previousDevice = audioActiveDevice;

        audioActiveDevice = null;
        audioConnectedDeviceName = "";

        if (invalidatePendingOperations) {
            invalidateAudioPendingOperations();
        }

        if (audioA2dpProxy == null) {
            if (!invalidatePendingOperations && previousDevice != null) {
                invalidateAudioPendingOperations();
            }
            return;
        }

        try {
            List<BluetoothDevice> devices =
                audioA2dpProxy.getConnectedDevices();

            if (devices == null || devices.isEmpty()) {
                if (!invalidatePendingOperations
                        && previousDevice != null) {
                    invalidateAudioPendingOperations();
                }
                invalidateAudioCompanionRequestForDeviceChange();
                return;
            }

            BluetoothDevice selected = null;

            try {
                java.lang.reflect.Method method =
                    audioA2dpProxy.getClass().getDeclaredMethod(
                        "getActiveDevice"
                    );

                selected = (BluetoothDevice) method.invoke(
                    audioA2dpProxy
                );
            } catch (ReflectiveOperationException |
                     SecurityException exception) {
                // Hidden API unavailable or inaccessible.
            }

            if (selected != null &&
                    !devices.contains(selected)) {
                selected = null;
            }

            if (selected == null && devices.size() == 1) {
                selected = devices.get(0);
            }

            if (selected == null) {
                if (!invalidatePendingOperations
                        && previousDevice != null) {
                    invalidateAudioPendingOperations();
                }
                return;
            }

            if (!invalidatePendingOperations
                    && previousDevice != null
                    && !previousDevice.equals(selected)) {
                invalidateAudioPendingOperations();
            }

            audioActiveDevice = selected;

            if (audioCompanionRequestedAddress != null &&
                    !audioCompanionRequestedAddress.equalsIgnoreCase(
                        selected.getAddress())) {
                invalidateAudioCompanionRequestForDeviceChange();
            }

            String name = selected.getName();
            audioConnectedDeviceName =
                name != null && !name.isEmpty()
                    ? name
                    : "Bluetooth audio device";

            scheduleAudioRestore();

        } catch (SecurityException exception) {
            audioActiveDevice = null;
            audioConnectedDeviceName = "";
        }
    }


    /**
     * Read-only A2DP codec diagnostic.
     * Never changes Bluetooth codec preferences.
     */
    private String readAudioCodecStatusDiagnostic() {
        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        RodinAudioController owner = this;

        if (owner.activity.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        BluetoothProfile proxy = owner.audioA2dpProxy;
        if (proxy == null) return "A2DP_UNAVAILABLE";

        BluetoothDevice device = owner.audioActiveDevice;
        if (device == null) return "DEVICE_UNAVAILABLE";

        try {
            java.lang.reflect.Method activeMethod = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = activeMethod.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            java.lang.reflect.Method method =
                proxy.getClass().getDeclaredMethod(
                    "getCodecStatus",
                    BluetoothDevice.class
                );

            Object result = method.invoke(proxy, device);

            if (!(result instanceof android.bluetooth.BluetoothCodecStatus)) {
                return "CODEC_STATUS_UNAVAILABLE";
            }

            android.bluetooth.BluetoothCodecStatus status =
                (android.bluetooth.BluetoothCodecStatus) result;

            android.bluetooth.BluetoothCodecConfig config =
                status.getCodecConfig();

            if (config == null) return "CODEC_CONFIG_UNAVAILABLE";

            StringBuilder diagnostic = new StringBuilder("OK")
                .append(";codec=").append(config.getCodecType())
                .append(";sampleRate=").append(config.getSampleRate())
                .append(";bits=").append(config.getBitsPerSample())
                .append(";channel=").append(config.getChannelMode())
                .append(";codecSpecific1=").append(
                    config.getCodecSpecific1());

            java.util.List<android.bluetooth.BluetoothCodecConfig> capabilities =
                status.getCodecsSelectableCapabilities();

            if (capabilities != null) {
                for (android.bluetooth.BluetoothCodecConfig capability
                        : capabilities) {
                    diagnostic.append(";cap=")
                        .append(capability.getCodecType())
                        .append(",")
                        .append(capability.getSampleRate())
                        .append(",")
                        .append(capability.getBitsPerSample())
                        .append(",")
                        .append(capability.getChannelMode());
                }
            }

            return diagnostic.toString();

        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            android.util.Log.e(
                "RodinAudioHub",
                "Bluetooth codec diagnostic invocation failed",
                cause != null ? cause : exception
            );
            return "INVOCATION_ERROR:"
                + (cause != null
                    ? cause.getClass().getSimpleName()
                    : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:"
                + exception.getClass().getSimpleName();
        }
    }

    /**
     * Schedule a read-only codec diagnostic on Android's main thread.
     * Returns 1 when scheduled, 0 when the owner is unavailable.
     */

    private String applyAudioCodecPreference(
            int codecType, int sampleRate, int bitsPerSample) {
        return applyAudioCodecPreference(
            codecType, sampleRate, bitsPerSample, -1);
    }

    private String applyAudioCodecPreference(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality) {
        audioAppliedDeviceAddress = null;
        audioAppliedConnectionGeneration = -1;

        if (activity.isFinishing() || activity.isDestroyed()) return "ACTIVITY_UNAVAILABLE";

        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        BluetoothProfile proxy = audioA2dpProxy;
        BluetoothDevice device = audioActiveDevice;

        if (proxy == null) return "A2DP_UNAVAILABLE";
        if (device == null) return "DEVICE_UNAVAILABLE";

        try {
            java.lang.reflect.Method activeMethod = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");
            Object active = activeMethod.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            java.lang.reflect.Method statusMethod = proxy.getClass()
                .getDeclaredMethod("getCodecStatus", BluetoothDevice.class);

            Object result = statusMethod.invoke(proxy, device);

            if (!(result instanceof android.bluetooth.BluetoothCodecStatus)) {
                return "CODEC_STATUS_UNAVAILABLE";
            }

            android.bluetooth.BluetoothCodecStatus status =
                (android.bluetooth.BluetoothCodecStatus) result;

            android.bluetooth.BluetoothCodecConfig currentConfig =
                status.getCodecConfig();

            if (currentConfig == null) return "CODEC_CONFIG_UNAVAILABLE";

            android.bluetooth.BluetoothCodecConfig selectedCapability = null;

            java.util.List<android.bluetooth.BluetoothCodecConfig> capabilities =
                status.getCodecsSelectableCapabilities();

            if (capabilities == null) return "CAPABILITIES_UNAVAILABLE";

            for (android.bluetooth.BluetoothCodecConfig capability
                    : capabilities) {
                if (capability.getCodecType() == codecType
                        && (capability.getSampleRate() & sampleRate) != 0
                        && (capability.getBitsPerSample() & bitsPerSample) != 0) {
                    selectedCapability = capability;
                    break;
                }
            }

            if (selectedCapability == null) return "UNSUPPORTED_SELECTION";

            int channelMode = selectedCapability.getChannelMode()
                & currentConfig.getChannelMode();

            if (channelMode == 0) {
                channelMode = selectedCapability.getChannelMode()
                    & android.bluetooth.BluetoothCodecConfig.CHANNEL_MODE_STEREO;
            }

            if (channelMode == 0) return "CHANNEL_MODE_UNAVAILABLE";

            android.bluetooth.BluetoothCodecConfig.Builder builder =
                new android.bluetooth.BluetoothCodecConfig.Builder()
                    .setCodecType(codecType)
                    .setCodecPriority(
                        android.bluetooth.BluetoothCodecConfig
                            .CODEC_PRIORITY_HIGHEST)
                    .setSampleRate(sampleRate)
                    .setBitsPerSample(bitsPerSample)
                    .setChannelMode(channelMode);

            if (codecType == currentConfig.getCodecType()) {
                builder
                    .setCodecSpecific1(currentConfig.getCodecSpecific1())
                    .setCodecSpecific2(currentConfig.getCodecSpecific2())
                    .setCodecSpecific3(currentConfig.getCodecSpecific3())
                    .setCodecSpecific4(currentConfig.getCodecSpecific4());
            }

            if (codecType == 4 && ldacQuality != -1) {
                if (ldacQuality < 1000 || ldacQuality > 1003) {
                    return "INVALID_LDAC_QUALITY";
                }
                builder.setCodecSpecific1(ldacQuality);
            } else if (codecType != 4 && ldacQuality != -1) {
                return "LDAC_QUALITY_NOT_APPLICABLE";
            }

            android.bluetooth.BluetoothCodecConfig requested = builder.build();

            if (!status.isCodecConfigSelectable(requested)) {
                return "CONFIG_NOT_SELECTABLE";
            }

            java.lang.reflect.Method applyMethod = proxy.getClass()
                .getDeclaredMethod(
                    "setCodecConfigPreference",
                    BluetoothDevice.class,
                    android.bluetooth.BluetoothCodecConfig.class);

            applyMethod.invoke(proxy, device, requested);

            audioAppliedDeviceAddress = device.getAddress();
            audioAppliedConnectionGeneration =
                audioConnectionGeneration.get();

            return "REQUEST_SENT";
        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            return "INVOCATION_ERROR:" + (cause != null
                ? cause.getClass().getSimpleName() : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:" + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:" + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:" + exception.getClass().getSimpleName();
        }
    }

    static String audioApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample) {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null) return "ACTIVITY_UNAVAILABLE";

        if (android.os.Looper.myLooper() != owner.main.getLooper()) {
            return "MAIN_THREAD_REQUIRED";
        }

        return owner.applyAudioCodecPreference(
            codecType, sampleRate, bitsPerSample);
    }


    static int audioRequestApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample) {
        return audioRequestApplyCodecPreference(
            codecType, sampleRate, bitsPerSample, -1);
    }

    static int audioRequestApplyCodecPreference(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality) {
        RodinAudioController owner = RodinActivity.currentAudio();
        if (owner == null) return 0;

        final int expectedConnectionGeneration =
            owner.audioConnectionGeneration.get();

        owner.audioRestoreManualGeneration =
            expectedConnectionGeneration;

        final int generation =
            owner.audioApplyGeneration.incrementAndGet();

        owner.audioApplyResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio()
                    || owner.activity.isFinishing()
                    || owner.activity.isDestroyed()
                    || generation != owner.audioApplyGeneration.get()
                    || expectedConnectionGeneration
                        != owner.audioConnectionGeneration.get()) {
                return;
            }

            owner.cancelAudioRestore();

            owner.audioApplyResult = owner.applyAudioCodecPreference(
                codecType, sampleRate, bitsPerSample, ldacQuality);
        });

        if (!posted) {
            owner.audioApplyResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    static int audioCancelPendingCodecApply() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()) {
            return 0;
        }

        owner.audioApplyGeneration.incrementAndGet();
        owner.audioApplyResult = "CANCELLED";
        return 1;
    }

    static String audioApplyCodecResult() {
        RodinAudioController owner = RodinActivity.currentAudio();
        return owner != null
            ? owner.audioApplyResult
            : "ACTIVITY_UNAVAILABLE";
    }

    static int audioRequestCodecDiagnostic() {
        RodinAudioController owner = RodinActivity.currentAudio();
        if (owner == null ||
                owner.activity.isFinishing() ||
                owner.activity.isDestroyed()) {
            return 0;
        }

        final int generation =
            owner.audioCodecDiagnosticGeneration.incrementAndGet();
        owner.audioCodecDiagnosticResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio() ||
                    owner.activity.isFinishing() ||
                    owner.activity.isDestroyed() ||
                    generation != owner.audioCodecDiagnosticGeneration.get()) {
                return;
            }

            owner.audioCodecDiagnosticResult =
                owner.readAudioCodecStatusDiagnostic();
        });

        if (!posted) {
            owner.audioCodecDiagnosticResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    /** Returns the latest read-only diagnostic snapshot. */
    static String audioCodecDiagnosticResult() {
        RodinAudioController owner = RodinActivity.currentAudio();
        return owner != null
            ? owner.audioCodecDiagnosticResult
            : "ACTIVITY_UNAVAILABLE";
    }




    static int audioRequestSavedProfile() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()) {
            return 0;
        }

        final int generation =
            owner.audioSavedProfileGeneration.incrementAndGet();

        owner.audioSavedProfileQueryResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio()
                    || owner.activity.isFinishing()
                    || owner.activity.isDestroyed()
                    || generation != owner.audioSavedProfileGeneration.get()) {
                return;
            }

            owner.audioSavedProfileQueryResult =
                owner.readSavedAudioProfile();
        });

        if (!posted) {
            owner.audioSavedProfileQueryResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    static String audioSavedProfileQueryResult() {
        RodinAudioController owner = RodinActivity.currentAudio();

        return owner != null
            ? owner.audioSavedProfileQueryResult
            : "ACTIVITY_UNAVAILABLE";
    }

    private String readSavedAudioProfile() {
        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        BluetoothProfile proxy = audioA2dpProxy;
        BluetoothDevice device = audioActiveDevice;

        if (proxy == null) return "A2DP_UNAVAILABLE";
        if (device == null) return "DEVICE_UNAVAILABLE";

        try {
            java.lang.reflect.Method method = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = method.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            org.json.JSONObject profile =
                AudioProfileStore.load(activity, device.getAddress());

            return profile != null
                ? "PROFILE_FOUND;" + profile.toString()
                : "NO_PROFILE";

        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            return "INVOCATION_ERROR:" + (cause != null
                ? cause.getClass().getSimpleName() : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:"
                + exception.getClass().getSimpleName();
        }
    }

    static String audioSavedProfileResult() {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null) return "ACTIVITY_UNAVAILABLE";

        if (android.os.Looper.myLooper() != owner.main.getLooper()) {
            return "MAIN_THREAD_REQUIRED";
        }

        return owner.readSavedAudioProfile();
    }

    private String saveAudioDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int expectedConnectionGeneration) {
        return saveAudioDeviceProfile(
            codecType, sampleRate, bitsPerSample,
            -1, expectedConnectionGeneration);
    }

    private String saveAudioDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality, int expectedConnectionGeneration) {
        if (ldacQuality != -1 &&
                (codecType != 4 ||
                 ldacQuality < 1000 ||
                 ldacQuality > 1003)) {
            return "INVALID_LDAC_QUALITY";
        }

        if (expectedConnectionGeneration < 0 ||
                audioConnectionGeneration.get() !=
                    expectedConnectionGeneration) {
            return "CONNECTION_CHANGED";
        }

        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        BluetoothProfile proxy = audioA2dpProxy;
        BluetoothDevice device = audioActiveDevice;

        if (proxy == null) return "A2DP_UNAVAILABLE";
        if (device == null) return "DEVICE_UNAVAILABLE";

        if (audioAppliedDeviceAddress == null
                || audioAppliedConnectionGeneration !=
                    expectedConnectionGeneration
                || !audioAppliedDeviceAddress.equalsIgnoreCase(
                    device.getAddress())) {
            return "APPLIED_DEVICE_MISMATCH";
        }

        try {
            java.lang.reflect.Method activeMethod = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = activeMethod.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            java.lang.reflect.Method statusMethod = proxy.getClass()
                .getDeclaredMethod(
                    "getCodecStatus", BluetoothDevice.class);

            Object result = statusMethod.invoke(proxy, device);

            if (!(result instanceof android.bluetooth.BluetoothCodecStatus)) {
                return "CODEC_STATUS_UNAVAILABLE";
            }

            android.bluetooth.BluetoothCodecStatus status =
                (android.bluetooth.BluetoothCodecStatus) result;

            android.bluetooth.BluetoothCodecConfig activeConfig =
                status.getCodecConfig();

            if (activeConfig == null
                    || activeConfig.getCodecType() != codecType
                    || activeConfig.getSampleRate() != sampleRate
                    || activeConfig.getBitsPerSample() != bitsPerSample) {
                return "ACTIVE_CODEC_MISMATCH";
            }

            if (ldacQuality != -1 &&
                    activeConfig.getCodecSpecific1() != ldacQuality) {
                return "ACTIVE_LDAC_QUALITY_MISMATCH";
            }

            java.util.List<android.bluetooth.BluetoothCodecConfig> capabilities =
                status.getCodecsSelectableCapabilities();

            if (capabilities == null) {
                return "CAPABILITIES_UNAVAILABLE";
            }

            boolean supported = false;

            for (android.bluetooth.BluetoothCodecConfig capability
                    : capabilities) {
                if (capability.getCodecType() == codecType
                        && (capability.getSampleRate() & sampleRate) != 0
                        && (capability.getBitsPerSample() & bitsPerSample) != 0) {
                    supported = true;
                    break;
                }
            }

            if (!supported) return "UNSUPPORTED_SELECTION";

            if (audioConnectionGeneration.get() !=
                    expectedConnectionGeneration) {
                return "CONNECTION_CHANGED";
            }

            org.json.JSONObject existingProfile =
                AudioProfileStore.load(activity, device.getAddress());

            boolean preserveAutoRestore =
                existingProfile != null
                    && existingProfile.optBoolean("autoRestore", false);

            AudioProfileStore.save(
                activity,
                device.getAddress(),
                device.getName(),
                codecType,
                sampleRate,
                bitsPerSample,
                ldacQuality,
                preserveAutoRestore);

            return "PROFILE_SAVED";

        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            return "INVOCATION_ERROR:" + (cause != null
                ? cause.getClass().getSimpleName() : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:"
                + exception.getClass().getSimpleName();
        }
    }

    static int audioRequestSaveDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int expectedConnectionGeneration) {
        return audioRequestSaveDeviceProfile(
            codecType, sampleRate, bitsPerSample,
            -1, expectedConnectionGeneration);
    }

    static int audioRequestSaveDeviceProfile(
            int codecType, int sampleRate, int bitsPerSample,
            int ldacQuality, int expectedConnectionGeneration) {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()) {
            return 0;
        }

        final int generation =
            owner.audioSaveProfileGeneration.incrementAndGet();

        owner.audioSaveProfileResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio()
                    || owner.activity.isFinishing()
                    || owner.activity.isDestroyed()
                    || generation != owner.audioSaveProfileGeneration.get()) {
                return;
            }

            owner.audioSaveProfileResult =
                owner.saveAudioDeviceProfile(
                    codecType, sampleRate, bitsPerSample,
                    ldacQuality, expectedConnectionGeneration);
        });

        if (!posted) {
            owner.audioSaveProfileResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    static String audioSaveDeviceProfileResult() {
        RodinAudioController owner = RodinActivity.currentAudio();

        return owner != null
            ? owner.audioSaveProfileResult
            : "ACTIVITY_UNAVAILABLE";
    }


    static int audioRequestSetAutoRestore(
            int expectedConnectionGeneration,
            boolean enabled,
            String expectedAddress) {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()
                || expectedConnectionGeneration < 0
                || expectedAddress == null
                || !BluetoothAdapter.checkBluetoothAddress(expectedAddress)) {
            return 0;
        }

        final int generation =
            owner.audioAutoRestoreGeneration.incrementAndGet();

        owner.audioAutoRestoreResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio()
                    || owner.activity.isFinishing()
                    || owner.activity.isDestroyed()
                    || generation != owner.audioAutoRestoreGeneration.get()) {
                return;
            }

            owner.audioAutoRestoreResult =
                owner.setSavedAudioAutoRestore(
                    expectedConnectionGeneration, expectedAddress, enabled);
        });

        if (!posted) {
            owner.audioAutoRestoreResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    static String audioAutoRestoreResult() {
        RodinAudioController owner = RodinActivity.currentAudio();
        return owner != null
            ? owner.audioAutoRestoreResult
            : "ACTIVITY_UNAVAILABLE";
    }


    private void registerAudioPresenceIfEnabled(String address) {
        if (address == null) return;

        org.json.JSONObject profile =
            AudioProfileStore.load(activity, address);

        if (profile == null ||
                !profile.optBoolean("autoRestore", false)) {
            return;
        }

        String result = AudioPresenceObserver.setObserving(
            activity, address, true);

        android.util.Log.i(
            "RodinAudioCDM",
            "ASSOCIATION_OBSERVATION=" + result
        );
    }

    private String setSavedAudioAutoRestore(
            int expectedConnectionGeneration,
            String expectedAddress,
            boolean enabled) {
        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        if (audioConnectionGeneration.get() !=
                expectedConnectionGeneration) {
            return "CONNECTION_CHANGED";
        }

        BluetoothProfile proxy = audioA2dpProxy;
        BluetoothDevice device = audioActiveDevice;

        if (proxy == null) return "A2DP_UNAVAILABLE";
        if (device == null) return "DEVICE_UNAVAILABLE";

        try {
            String address = device.getAddress();

            if (address == null
                    || !expectedAddress.equalsIgnoreCase(address)) {
                return "DEVICE_CHANGED";
            }

            java.lang.reflect.Method method = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = method.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            if (audioConnectionGeneration.get() !=
                    expectedConnectionGeneration) {
                return "CONNECTION_CHANGED";
            }

            org.json.JSONObject previousProfile =
                AudioProfileStore.load(activity, address);

            if (previousProfile == null) {
                return "PROFILE_NOT_FOUND";
            }

            boolean previousEnabled =
                previousProfile.optBoolean("autoRestore", false);

            if (!AudioProfileStore.setAutoRestore(
                    activity, address, enabled)) {
                return "PROFILE_UPDATE_FAILED";
            }

            String observationResult =
                AudioPresenceObserver.setObserving(
                    activity, address, enabled);

            android.util.Log.i(
                "RodinAudioCDM",
                "AUTO_RESTORE_CDM=" + observationResult
            );

            String expectedObservationResult = enabled
                ? "OBSERVATION_REGISTERED"
                : "OBSERVATION_STOPPED";

            if (!expectedObservationResult.equals(observationResult)) {
                boolean restored = AudioProfileStore.setAutoRestore(
                    activity, address, previousEnabled);

                if (!restored) {
                    android.util.Log.e(
                        "RodinAudioCDM",
                        "AUTO_RESTORE_ROLLBACK_FAILED"
                    );
                    return "AUTO_RESTORE_ROLLBACK_FAILED";
                }

                return "CDM_" + observationResult;
            }

            return "AUTO_RESTORE_UPDATED;" + enabled;

        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            return "INVOCATION_ERROR:" + (cause != null
                ? cause.getClass().getSimpleName() : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:"
                + exception.getClass().getSimpleName();
        }
    }

    static int audioRequestDeleteDeviceProfile(
            int expectedConnectionGeneration,
            String expectedAddress) {
        RodinAudioController owner = RodinActivity.currentAudio();

        if (owner == null
                || owner.activity.isFinishing()
                || owner.activity.isDestroyed()) {
            return 0;
        }

        final int generation =
            owner.audioDeleteProfileGeneration.incrementAndGet();

        owner.audioDeleteProfileResult = "PENDING";

        boolean posted = owner.main.post(() -> {
            if (owner != RodinActivity.currentAudio()
                    || owner.activity.isFinishing()
                    || owner.activity.isDestroyed()
                    || generation !=
                        owner.audioDeleteProfileGeneration.get()) {
                return;
            }

            owner.audioDeleteProfileResult =
                owner.deleteSavedAudioProfile(
                    expectedConnectionGeneration,
                    expectedAddress);
        });

        if (!posted) {
            owner.audioDeleteProfileResult = "POST_FAILED";
            return 0;
        }

        return 1;
    }

    static String audioDeleteDeviceProfileResult() {
        RodinAudioController owner = RodinActivity.currentAudio();

        return owner != null
            ? owner.audioDeleteProfileResult
            : "ACTIVITY_UNAVAILABLE";
    }

    private String deleteSavedAudioProfile(
            int expectedConnectionGeneration,
            String expectedAddress) {
        if (activity.isFinishing() || activity.isDestroyed()) {
            return "ACTIVITY_UNAVAILABLE";
        }

        if (activity.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return "PERMISSION_REQUIRED";
        }

        if (audioConnectionGeneration.get() !=
                expectedConnectionGeneration) {
            return "CONNECTION_CHANGED";
        }

        if (expectedAddress == null
                || !android.bluetooth.BluetoothAdapter
                    .checkBluetoothAddress(expectedAddress)) {
            return "INVALID_ADDRESS";
        }

        BluetoothProfile proxy = audioA2dpProxy;
        BluetoothDevice device = audioActiveDevice;

        if (proxy == null) return "A2DP_UNAVAILABLE";
        if (device == null) return "DEVICE_UNAVAILABLE";

        try {
            String activeAddress = device.getAddress();
            if (activeAddress == null
                    || !expectedAddress.equalsIgnoreCase(activeAddress)) {
                return "DEVICE_CHANGED";
            }
            java.lang.reflect.Method method = proxy.getClass()
                .getDeclaredMethod("getActiveDevice");

            Object active = method.invoke(proxy);

            if (!(active instanceof BluetoothDevice)
                    || !device.equals(active)) {
                return "ACTIVE_DEVICE_UNVERIFIED";
            }

            String address = device.getAddress();

            org.json.JSONObject savedProfile =
                AudioProfileStore.load(activity, address);

            if (savedProfile == null) {
                return "NO_PROFILE";
            }

            if (audioConnectionGeneration.get() !=
                    expectedConnectionGeneration) {
                return "CONNECTION_CHANGED";
            }

            boolean observing =
                savedProfile.optBoolean("autoRestore", false);

            if (observing) {
                String stopResult =
                    AudioPresenceObserver.setObserving(
                        activity, address, false);

                android.util.Log.i(
                    "RodinAudioCDM",
                    "DELETE_PROFILE_STOP_OBSERVATION=" + stopResult
                );

                if (!"OBSERVATION_STOPPED".equals(stopResult)) {
                    return "CDM_STOP_FAILED:" + stopResult;
                }
            }

            if (AudioProfileStore.delete(activity, address)) {
                return "PROFILE_DELETED";
            }

            if (observing) {
                String restartResult =
                    AudioPresenceObserver.setObserving(
                        activity, address, true);

                android.util.Log.w(
                    "RodinAudioCDM",
                    "DELETE_PROFILE_RESTORE_OBSERVATION=" + restartResult
                );

                if (!"OBSERVATION_REGISTERED".equals(restartResult)) {
                    return "DELETE_FAILED_CDM_RESTORE_FAILED:"
                        + restartResult;
                }
            }

            return "DELETE_FAILED";

        } catch (java.lang.reflect.InvocationTargetException exception) {
            Throwable cause = exception.getCause();
            return "INVOCATION_ERROR:" + (cause != null
                ? cause.getClass().getSimpleName() : "Unknown");
        } catch (ReflectiveOperationException exception) {
            return "REFLECTION_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (SecurityException exception) {
            return "SECURITY_ERROR:"
                + exception.getClass().getSimpleName();
        } catch (RuntimeException exception) {
            return "RUNTIME_ERROR:"
                + exception.getClass().getSimpleName();
        }
    }
}

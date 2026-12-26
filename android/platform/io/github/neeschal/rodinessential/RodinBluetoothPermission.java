package io.github.neeschal.rodinessential;

import android.Manifest;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothManager;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Handler;

/** Owns permission dispatch on the main thread and the native result generation. */
final class RodinBluetoothPermission {
    private static final int REQUEST_CODE = 4107;
    private static volatile int generation;

    private final RodinActivity activity;
    private final Handler main;
    private boolean pending;

    RodinBluetoothPermission(RodinActivity activity, Handler main) {
        this.activity = activity;
        this.main = main;
    }

    static int generation() {
        return generation;
    }

    void clearPending() {
        pending = false;
    }

    void onResult(int requestCode) {
        if (requestCode == REQUEST_CODE) {
            pending = false;
            generation++;
        }
    }

    /**
     * Bluetooth status:
     * 0 = unavailable
     * 1 = disabled
     * 2 = permission required
     * 3 = enabled and authorized
     */
    int status() {
        BluetoothManager manager =
            (BluetoothManager) activity.getSystemService(Context.BLUETOOTH_SERVICE);

        if (manager == null) return 0;

        BluetoothAdapter adapter = manager.getAdapter();
        if (adapter == null) return 0;

        if (activity.checkSelfPermission(
                Manifest.permission.BLUETOOTH_CONNECT)
                != PackageManager.PERMISSION_GRANTED) {
            return 2;
        }

        try {
            return adapter.isEnabled() ? 3 : 1;
        } catch (SecurityException exception) {
            return 2;
        }
    }


    /**
     * Requests Bluetooth access only after explicit user interaction.
     * Returns 1 if the request was dispatched, otherwise 0.
     */
    int request() {
        main.post(() -> {
            if (activity.isFinishing() || activity.isDestroyed()) return;

            if (pending) return;

            if (activity.checkSelfPermission(
                    Manifest.permission.BLUETOOTH_CONNECT)
                    != PackageManager.PERMISSION_GRANTED) {
                pending = true;
                try {
                    activity.requestPermissions(
                        new String[] {
                            Manifest.permission.BLUETOOTH_CONNECT
                        },
                        REQUEST_CODE
                    );
                } catch (RuntimeException exception) {
                    pending = false;
                    generation++;
                }
            }
        });

        return 1;
    }
}

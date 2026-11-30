// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
package io.github.teero888.mtrain;

import android.content.Context;
import android.media.midi.MidiDevice;
import android.media.midi.MidiDeviceInfo;
import android.media.midi.MidiManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.util.SparseArray;
import java.util.Collection;

/**
 * Finds MIDI devices through MidiManager (USB, and Bluetooth devices once paired in the system settings), opens each one
 * and hands it to native code (csrc/android_midi.c), which reads it with the NDK's AMidi (D325). Each device gets a
 * slot number (0-31) that native code uses as its "client" number. Runs on the main thread.
 */
final class MidiBridge {
    private static final String TAG = "mtrain";
    private static final int SLOTS = 32; // as csrc/android_midi.c

    private static MidiManager manager;
    private static MidiManager.DeviceCallback callback;
    private static final SparseArray<MidiDevice> open = new SparseArray<>(); // slot -> device
    private static final int[] slotIds = new int[SLOTS];                      // slot -> MidiDeviceInfo id, -1 free
    private static final Handler main = new Handler(Looper.getMainLooper());

    static native boolean nativeDeviceAdded(int slot, MidiDevice device, String name);
    static native void nativeDeviceRemoved(int slot);

    private MidiBridge() {}

    static void start(Context context) {
        if (manager != null) return;
        manager = context.getSystemService(MidiManager.class);
        if (manager == null) {
            Log.w(TAG, "no MIDI service");
            return;
        }
        java.util.Arrays.fill(slotIds, -1);
        callback = new MidiManager.DeviceCallback() {
            @Override
            public void onDeviceAdded(MidiDeviceInfo info) { add(info); }

            @Override
            public void onDeviceRemoved(MidiDeviceInfo info) { remove(info); }
        };
        if (Build.VERSION.SDK_INT >= 33) {
            manager.registerDeviceCallback(MidiManager.TRANSPORT_MIDI_BYTE_STREAM, context.getMainExecutor(), callback);
            Collection<MidiDeviceInfo> devices = manager.getDevicesForTransport(MidiManager.TRANSPORT_MIDI_BYTE_STREAM);
            for (MidiDeviceInfo info : devices) add(info);
        } else {
            manager.registerDeviceCallback(callback, main);
            for (MidiDeviceInfo info : legacyDevices()) add(info);
        }
    }

    @SuppressWarnings("deprecation")
    private static MidiDeviceInfo[] legacyDevices() { return manager.getDevices(); }

    static void stop() {
        if (manager == null) return;
        manager.unregisterDeviceCallback(callback);
        for (int slot = 0; slot < SLOTS; slot++) {
            if (slotIds[slot] >= 0) close(slot);
        }
        manager = null;
    }

    private static int slotOf(int id) {
        for (int slot = 0; slot < SLOTS; slot++) {
            if (slotIds[slot] == id) return slot;
        }
        return -1;
    }

    private static String nameOf(MidiDeviceInfo info) {
        Bundle p = info.getProperties();
        String name = p.getString(MidiDeviceInfo.PROPERTY_NAME);
        if (name == null || name.isEmpty()) name = p.getString(MidiDeviceInfo.PROPERTY_PRODUCT);
        if (name == null || name.isEmpty()) name = "MIDI device " + info.getId();
        return name;
    }

    private static void add(MidiDeviceInfo info) {
        if (info.getOutputPortCount() == 0 || slotOf(info.getId()) >= 0) return; // nothing to read, or known
        int slot = slotOf(-1);
        if (slot < 0) return;
        slotIds[slot] = info.getId();
        final String name = nameOf(info);
        manager.openDevice(info, device -> {
            if (device == null) {
                Log.w(TAG, "could not open MIDI device " + name);
                slotIds[slot] = -1;
                return;
            }
            if (slotIds[slot] != info.getId() || !nativeDeviceAdded(slot, device, name)) {
                try { device.close(); } catch (java.io.IOException e) { }
                if (slotIds[slot] == info.getId()) slotIds[slot] = -1;
                return;
            }
            open.put(slot, device);
        }, main);
    }

    private static void remove(MidiDeviceInfo info) {
        int slot = slotOf(info.getId());
        if (slot >= 0) close(slot);
    }

    private static void close(int slot) {
        nativeDeviceRemoved(slot);
        MidiDevice device = open.get(slot);
        open.remove(slot);
        slotIds[slot] = -1;
        if (device != null) {
            try { device.close(); } catch (java.io.IOException e) { }
        }
    }
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
package io.github.teero888.mtrain;

import android.content.ClipData;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.database.ContentObserver;
import android.database.Cursor;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.provider.Settings;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.util.ArrayList;
import java.util.List;
import org.libsdl.app.SDLActivity;

/**
 * mtrain's activity: SDL runs the app (libmain.so, SDL_main); MidiBridge feeds it MIDI devices (D325); pickFiles opens
 * the system's file picker for importing pieces (and SoundFonts), copying each chosen file into the app's cache under its
 * own name so the library sees a normal file with its extension. Orientation (D346): landscape, unless the phone's
 * auto-rotate is on, which then also allows portrait.
 */
public class MtrainActivity extends SDLActivity {
    private static final String TAG = "mtrain";
    private static final int PICK_FILES = 0x6d74; // "mt"

    static native void nativeFilesPicked(String[] paths);

    private ContentObserver rotationObserver;

    @Override
    protected String[] getLibraries() {
        return new String[] { "c++_shared", "fluidsynth", "SDL3", "main" };
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        // The native libraries are loaded by now, so devices can be handed over from the start.
        if (!mBrokenLibraries) MidiBridge.start(this);
        applyOrientation();
        rotationObserver = new ContentObserver(new Handler(Looper.getMainLooper())) {
            @Override
            public void onChange(boolean selfChange) {
                applyOrientation();
            }
        };
        getContentResolver().registerContentObserver(Settings.System.getUriFor(Settings.System.ACCELEROMETER_ROTATION),
                                                     false, rotationObserver);
    }

    @Override
    protected void onDestroy() {
        if (rotationObserver != null) getContentResolver().unregisterContentObserver(rotationObserver);
        MidiBridge.stop();
        super.onDestroy();
    }

    /** SDL's own choice (any orientation for a resizable window) is replaced by applyOrientation's. */
    @Override
    public void setOrientationBis(int w, int h, boolean resizable, String hint) {
        applyOrientation();
    }

    /** D346: auto-rotate on: any orientation, following the sensor; off: landscape. */
    private void applyOrientation() {
        boolean autoRotate = Settings.System.getInt(getContentResolver(), Settings.System.ACCELEROMETER_ROTATION, 0) == 1;
        int req = autoRotate ? ActivityInfo.SCREEN_ORIENTATION_FULL_USER : ActivityInfo.SCREEN_ORIENTATION_USER_LANDSCAPE;
        runOnUiThread(() -> setRequestedOrientation(req));
    }

    /** Called from native code (any thread). */
    public void pickFiles() {
        runOnUiThread(() -> {
            Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);
            intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
            try {
                startActivityForResult(intent, PICK_FILES);
            } catch (Exception e) {
                Log.w(TAG, "no file picker: " + e);
            }
        });
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        if (requestCode != PICK_FILES) {
            super.onActivityResult(requestCode, resultCode, data);
            return;
        }
        if (resultCode != RESULT_OK || data == null) return;
        final List<Uri> uris = new ArrayList<>();
        ClipData clip = data.getClipData();
        if (clip != null) {
            for (int i = 0; i < clip.getItemCount(); i++) uris.add(clip.getItemAt(i).getUri());
        } else if (data.getData() != null) {
            uris.add(data.getData());
        }
        // Copying can take a while (a SoundFont is hundreds of MB): not on the UI thread.
        new Thread(() -> {
            File dir = new File(getCacheDir(), "import");
            dir.mkdirs();
            List<String> paths = new ArrayList<>();
            for (Uri uri : uris) {
                String name = displayName(uri);
                File out = new File(dir, name);
                try (InputStream in = getContentResolver().openInputStream(uri);
                     OutputStream os = new FileOutputStream(out)) {
                    if (in == null) continue;
                    byte[] buf = new byte[1 << 16];
                    int n;
                    while ((n = in.read(buf)) > 0) os.write(buf, 0, n);
                    paths.add(out.getAbsolutePath());
                } catch (Exception e) {
                    Log.w(TAG, "could not copy " + uri + ": " + e);
                }
            }
            if (!paths.isEmpty()) nativeFilesPicked(paths.toArray(new String[0]));
        }, "mtrain-import").start();
    }

    private String displayName(Uri uri) {
        String name = null;
        try (Cursor c = getContentResolver().query(uri, new String[] { OpenableColumns.DISPLAY_NAME }, null, null, null)) {
            if (c != null && c.moveToFirst()) name = c.getString(0);
        } catch (Exception e) {
            Log.w(TAG, "no name for " + uri + ": " + e);
        }
        if (name == null || name.isEmpty()) name = uri.getLastPathSegment();
        if (name == null || name.isEmpty()) name = "import";
        return name.replace('/', '_');
    }
}

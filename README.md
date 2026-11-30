# mtrain

A piano trainer for Linux and Android with a game-like feel, inspired by osu!.

Import a MIDI or MusicXML piece, plug in a MIDI keyboard and practise from the sheet music. Each hand can wait for
you, be judged while you play in time, or be played for you. Pick the bars you want to work on, get a grade after
each run and watch your accuracy and tempo improve over time. Click any symbol in the score to learn what it means.

## Download

Each [release](https://github.com/Teero888/mtrain/releases) has an AppImage and a tarball for Linux (x86_64) and an
APK for Android.

## Build

You need Linux (X11 or Wayland). On Arch:

```sh
sudo pacman -S c3c gcc sdl3 fluidsynth alsa-lib fontconfig soundfont-fluid
```

Then:

```sh
git clone https://github.com/Teero888/mtrain.git
cd mtrain
c3c build mtrain
./build/mtrain
```

mtrain is built with [C3](https://c3-lang.org/) 0.8.6.

## Android

mtrain also runs on Android phones and tablets (Android 10 and newer, 64-bit ARM, USB and Bluetooth MIDI keyboards).
You need the Android SDK and NDK, CMake and Ninja; on Arch:

```sh
paru -S android-ndk android-sdk-cmdline-tools-latest android-sdk-build-tools android-sdk-platform-tools android-platform
sudo pacman -S cmake ninja jdk-openjdk android-udev
```

Then build the APK (the first build also downloads and builds SDL3 and FluidSynth):

```sh
scripts/android/build.sh           # build/android/mtrain.apk
scripts/android/build.sh --run     # build, install over USB and start it
adb logcat -s mtrain               # mtrain's messages
```

No SoundFont comes with mtrain: pick an `.sf2` file in mtrain (main menu or Settings) to hear the piano.

## Licence

[AGPL-3.0-only](LICENSE). Bundled libraries and fonts keep their own licences.

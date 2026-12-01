# mtrain

A piano trainer for Linux, Windows and Android with a game-like feel, inspired by osu!.

Import a MIDI or MusicXML piece, plug in a MIDI keyboard and practise from the sheet music. Each hand can wait for
you, be judged while you play in time, or be played for you. Pick the bars you want to work on, get a grade after
each run and watch your accuracy and tempo improve over time. Click any symbol in the score to learn what it means.

## Download

Check the [releases](https://github.com/Teero888/mtrain/releases).

On Windows (10 and newer, x64 or ARM64), take `mtrain-<version>-windows-<arch>-setup.exe` to install mtrain (no admin
rights needed), or the `.zip` to unzip it anywhere and run `mtrain.exe`. The files aren't signed, so Windows SmartScreen
may warn the first time: choose "More info", then "Run anyway". No SoundFont comes with mtrain: pick an `.sf2` file in
mtrain (main menu or Settings) to hear the piano.

## Screenshots
<table>
  <tr>
    <td width="50%" align="center">
      <img src="https://github.com/user-attachments/assets/d44ba584-3fc8-4156-85ce-c3f07d54bf95" alt="Screenshot 1" width="100%" />
      <br />
      <sub>Setup before playing </sub>
    </td>
    <td width="50%" align="center">
      <img src="https://github.com/user-attachments/assets/7d5fdf4a-880a-4019-8343-5a155775f564" alt="Screenshot 2" width="100%" />
      <br />
      <sub>Sight reading training mode</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="https://github.com/user-attachments/assets/d535618a-73f1-4389-b52b-799329b8fd8a" alt="Screenshot 3" width="100%" />
      <br />
      <sub>Playing with scoring</sub>
    </td>
    <td width="50%" align="center">
      <img src="https://github.com/user-attachments/assets/cdb8c82e-c5e5-4b21-a622-8bf3047daa48" alt="Screenshot 4" width="100%" />
      <br />
      <sub>Statistics</sub>
    </td>
  </tr>
</table>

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

## Windows

You need Visual Studio 2022 or newer (or its Build Tools) with the "Desktop development with C++" workload, Git for
Windows and [C3](https://github.com/c3lang/c3c/releases) 0.8.6 on your `PATH`. In Git Bash, fetch SDL3 and FluidSynth:

```sh
scripts/windows/get-deps.sh x64        # or arm64
```

Then build in a "Developer PowerShell for VS" (for ARM64 on an x64 PC: `Enter-VsDevShell` with `-Arch arm64
-HostArch amd64`):

```powershell
scripts\windows\build.ps1 x64           # build\mtrain.exe
$env:PATH = "$PWD\build\windows\x64\bin;$env:PATH"; .\build\mtrain.exe
```

`scripts/windows/package.sh <version> <arch>` makes the zip and, with [Inno Setup 6](https://jrsoftware.org/isinfo.php),
the installer.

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

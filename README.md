# mtrain

A piano trainer for Linux, Windows and Android. Inspired by osu!.

## Download

Check the [releases](https://github.com/Teero888/mtrain/releases).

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

mtrain is built with its fork of the [C3](https://c3-lang.org/) compiler: C3 0.8.6 plus the `android-arm` target (32-bit
ARM Android). The stock 0.8.6 can't read mtrain's project.json. Build the fork once (it downloads its own LLVM; on
Windows, in a "Developer PowerShell for VS"):

```sh
git clone -b android-arm https://github.com/Teero888/c3c.git
cd c3c
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DC3_FETCH_LLVM=ON
cmake --build build
cmake --install build --prefix ~/.local   # ~/.local/bin/c3c (have ~/.local/bin ahead of /usr/bin in PATH)
```

### Linux

You need Linux (X11 or Wayland). On Arch:

```sh
sudo pacman -S gcc sdl3 fluidsynth alsa-lib fontconfig soundfont-fluid
```

Then:

```sh
git clone https://github.com/Teero888/mtrain.git
cd mtrain
c3c build mtrain
./build/mtrain
```

### Windows

You need Visual Studio 2022 or newer (or its Build Tools) with the "Desktop development with C++" workload, Git for
Windows and the C3 fork (above) on your `PATH`. In Git Bash, fetch SDL3 and FluidSynth:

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

### Android

mtrain also runs on Android phones and tablets (Android 10 and newer, 64-bit and 32-bit ARM, USB and Bluetooth MIDI
keyboards). There are two APKs: `mtrain-arm64` for 64-bit Android and `mtrain-armv7` for 32-bit Android (also on
phones with a 64-bit processor that run a 32-bit Android). You need the Android SDK and NDK, CMake and Ninja; on Arch:

```sh
paru -S android-ndk android-sdk-cmdline-tools-latest android-sdk-build-tools android-sdk-platform-tools android-platform
sudo pacman -S cmake ninja jdk-openjdk android-udev
```

Then build the APKs (the first build also downloads and builds SDL3 and FluidSynth for each ABI):

```sh
scripts/android/build.sh                      # build/android/mtrain-arm64.apk and mtrain-armv7.apk
scripts/android/build.sh --abi armeabi-v7a    # only one
scripts/android/build.sh --run                # build for the phone's ABI, install over USB and start it
adb logcat -s mtrain               # mtrain's messages
```

No SoundFont comes with mtrain: pick an `.sf2` file in mtrain (main menu or Settings) to hear the piano.

## Licence

[AGPL-3.0-only](LICENSE). Bundled libraries and fonts keep their own licences.

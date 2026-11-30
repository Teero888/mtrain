#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Builds the Android APK (D323, D326: a plain script, no Gradle) into build/android/mtrain.apk.
#   scripts/android/build.sh            build
#   scripts/android/build.sh --install  build, then install on the phone over USB (adb)
#   scripts/android/build.sh --run      build, install and start it
# Needs the SDK and NDK (D335): ANDROID_HOME (default /opt/android-sdk), NDK_HOME (default /opt/android-ndk).
# SDL3 and FluidSynth are downloaded once (pinned versions, checked hashes) and built into build/android/prefix.
# Release builds (CI): MTRAIN_KEYSTORE (+ MTRAIN_KEYSTORE_PASS, MTRAIN_KEY_ALIAS, MTRAIN_KEY_PASS) signs with that key
# instead of the debug key, and the APK is not debuggable; MTRAIN_VERSION_NAME / MTRAIN_VERSION_CODE set its version.
set -euo pipefail
cd "$(dirname "$0")/../.."

install=0
run=0
for a in "$@"; do
	case $a in
		--install) install=1 ;;
		--run) install=1; run=1 ;;
		*) echo "unknown argument: $a" >&2; exit 2 ;;
	esac
done

SDK=${ANDROID_HOME:-/opt/android-sdk}
NDK=${NDK_HOME:-${ANDROID_NDK_HOME:-/opt/android-ndk}}
MIN_API=29     # D336: Android 10, AMidi
TARGET_API=37  # D336
ABI=arm64-v8a  # D337
TRIPLE=aarch64-linux-android
TOOLS=$NDK/toolchains/llvm/prebuilt/linux-x86_64
CC=$TOOLS/bin/$TRIPLE$MIN_API-clang
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
PLATFORM_JAR=$(ls -d "$SDK"/platforms/android-"$TARGET_API"*/android.jar | sort -V | tail -1)
APP_ID=io.github.teero888.mtrain

SDL_VERSION=3.4.20
SDL_SHA256=f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f
FS_VERSION=2.6.3
FS_SHA256=c51ebe04c8a445f4a7dd5a86e09a27b5c5af547756574edc52fc61c88ebe8427

out=build/android
prefix=$out/prefix
mkdir -p "$out/dl" "$out/src" "$prefix/lib"

fetch() { # url file sha256
	if [[ ! -f $out/dl/$2 ]]; then
		echo "download $2"
		curl -fsSL -o "$out/dl/$2.part" "$1"
		mv "$out/dl/$2.part" "$out/dl/$2"
	fi
	echo "$3  $out/dl/$2" | sha256sum -c --quiet -
}

cmake_android=(-G Ninja -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI=$ABI
               -DANDROID_PLATFORM=android-$MIN_API -DANDROID_STL=c++_shared -DCMAKE_BUILD_TYPE=Release)

# ---- SDL3 (D324)
if [[ ! -f $prefix/lib/libSDL3.so ]]; then
	fetch "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL3-$SDL_VERSION.tar.gz" \
		"SDL3-$SDL_VERSION.tar.gz" $SDL_SHA256
	rm -rf "$out/src/SDL3-$SDL_VERSION" "$out/sdl3-build"
	tar -xzf "$out/dl/SDL3-$SDL_VERSION.tar.gz" -C "$out/src"
	echo "build SDL3 $SDL_VERSION"
	cmake -S "$out/src/SDL3-$SDL_VERSION" -B "$out/sdl3-build" "${cmake_android[@]}" -DSDL_SHARED=ON -DSDL_STATIC=OFF \
		-DSDL_TEST_LIBRARY=OFF -DCMAKE_INSTALL_PREFIX="$PWD/$prefix" > "$out/sdl3-cmake.log"
	cmake --build "$out/sdl3-build" > "$out/sdl3-build.log"
	cmake --install "$out/sdl3-build" > /dev/null
fi

# ---- FluidSynth (D03), without glib (osal=cpp11) and without its own audio drivers (miniaudio plays)
if [[ ! -f $prefix/lib/libfluidsynth.so ]]; then
	fetch "https://github.com/FluidSynth/fluidsynth/archive/refs/tags/v$FS_VERSION.tar.gz" \
		"fluidsynth-$FS_VERSION.tar.gz" $FS_SHA256
	rm -rf "$out/src/fluidsynth-$FS_VERSION" "$out/fs-build"
	tar -xzf "$out/dl/fluidsynth-$FS_VERSION.tar.gz" -C "$out/src"
	echo "build FluidSynth $FS_VERSION"
	off=()
	for o in alsa aufile dbus ipv6 jack ladspa libsndfile midishare opensles oboe network oss sdl3 pulseaudio pipewire \
	         readline openmp native-dls signalsmith systemd; do
		off+=("-Denable-$o=OFF")
	done
	cmake -S "$out/src/fluidsynth-$FS_VERSION" -B "$out/fs-build" "${cmake_android[@]}" -Dosal=cpp11 \
		-DBUILD_SHARED_LIBS=ON "${off[@]}" > "$out/fs-cmake.log"
	cmake --build "$out/fs-build" --target libfluidsynth > "$out/fs-build.log"
	cp "$out/fs-build/src/libfluidsynth.so" "$prefix/lib/"
fi

# ---- mtrain: c3c builds a static library (C3 + csrc + miniaudio/stb), the NDK's clang links libmain.so
echo "build mtrain"
c3c build mtrain-android --android-ndk "$NDK" --android-api $MIN_API --cc "$CC" > "$out/c3c.log" 2>&1 \
	|| { cat "$out/c3c.log"; exit 1; }
stage=$out/stage
rm -rf "$stage"
mkdir -p "$stage/lib/$ABI" "$stage/assets/bundled" "$out/classes" "$out/dex"
"$CC" -shared -o "$stage/lib/$ABI/libmain.so" -Wl,--whole-archive build/mtrain-android.a -Wl,--no-whole-archive \
	-L"$prefix/lib" -lSDL3 -lfluidsynth -lamidi -landroid -llog -lGLESv3 -lm -ldl \
	-Wl,-soname,libmain.so -Wl,-z,defs -Wl,--gc-sections -Wl,-z,max-page-size=16384
cp "$prefix/lib/libSDL3.so" "$prefix/lib/libfluidsynth.so" "$TOOLS/sysroot/usr/lib/$TRIPLE/libc++_shared.so" \
	"$stage/lib/$ABI/"
for so in "$stage/lib/$ABI"/*.so; do "$TOOLS/bin/llvm-strip" --strip-unneeded "$so"; done

# ---- Java: SDL's activity classes + ours (android/java), to classes.dex
echo "build java"
rm -rf "$out/classes"/* "$out/dex"/*
mapfile -t java < <(find "$out/src/SDL3-$SDL_VERSION/android-project/app/src/main/java" android/java -name '*.java')
javac --release 17 -nowarn -Xlint:none -cp "$PLATFORM_JAR" -d "$out/classes" "${java[@]}" > "$out/javac.log" 2>&1 \
	|| { cat "$out/javac.log"; exit 1; }
mapfile -t classes < <(find "$out/classes" -name '*.class')
"$BT/d8" --release --min-api $MIN_API --lib "$PLATFORM_JAR" --output "$out/dex" "${classes[@]}"

# ---- resources (fonts, translations) go into the APK's assets; mtrain unpacks them on first start
# (under bundled/: on Android SDL_LoadFile looks in the app's own files first, where they are unpacked to resources/)
cp -r resources "$stage/assets/bundled/resources"
# files.txt lists them, under a build stamp: a new APK unpacks them again.
(cd "$stage/assets/bundled" && { echo "# build $(date +%s)"; find resources -type f ! -name '.*' | sort; } > files.txt && mv files.txt resources/)

# ---- APK: manifest + icon (aapt2), dex, native libraries (stored uncompressed, page-aligned), signed
echo "package"
rm -rf "$out/res-compiled"
mkdir -p "$out/res-compiled"
"$BT/aapt2" compile --dir android/res -o "$out/res-compiled/res.zip"
# --debug-mode (without a release key): a debug build, so adb run-as can look at mtrain's files
link_args=(--min-sdk-version $MIN_API --target-sdk-version $TARGET_API)
[[ -z ${MTRAIN_KEYSTORE:-} ]] && link_args+=(--debug-mode)
[[ -n ${MTRAIN_VERSION_NAME:-} ]] && link_args+=(--version-name "$MTRAIN_VERSION_NAME")
[[ -n ${MTRAIN_VERSION_CODE:-} ]] && link_args+=(--version-code "$MTRAIN_VERSION_CODE")
[[ -n ${MTRAIN_VERSION_NAME:-}${MTRAIN_VERSION_CODE:-} ]] && link_args+=(--replace-version) # over the manifest's
"$BT/aapt2" link -o "$out/unaligned.apk" -I "$PLATFORM_JAR" --manifest android/AndroidManifest.xml "${link_args[@]}" \
	-A "$stage/assets" "$out/res-compiled/res.zip"
cp "$out/dex/classes.dex" "$stage/"
(cd "$stage" && zip -q -0 -r ../unaligned.apk lib && zip -q -r ../unaligned.apk classes.dex)
"$BT/zipalign" -f -P 16 4 "$out/unaligned.apk" "$out/aligned.apk"
if [[ -n ${MTRAIN_KEYSTORE:-} ]]; then
	# The release key (passwords from the environment, never on the command line)
	export MTRAIN_KEY_PASS=${MTRAIN_KEY_PASS:-${MTRAIN_KEYSTORE_PASS:?MTRAIN_KEYSTORE_PASS is needed with MTRAIN_KEYSTORE}}
	"$BT/apksigner" sign --ks "$MTRAIN_KEYSTORE" --ks-key-alias "${MTRAIN_KEY_ALIAS:-mtrain}" \
		--ks-pass env:MTRAIN_KEYSTORE_PASS --key-pass env:MTRAIN_KEY_PASS --out "$out/mtrain.apk" "$out/aligned.apk"
else
	keystore=$HOME/.android/debug.keystore
	if [[ ! -f $keystore ]]; then
		mkdir -p "$(dirname "$keystore")"
		keytool -genkeypair -keystore "$keystore" -storepass android -keypass android -alias androiddebugkey \
			-keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" > /dev/null 2>&1
	fi
	"$BT/apksigner" sign --ks "$keystore" --ks-pass pass:android --key-pass pass:android --out "$out/mtrain.apk" \
		"$out/aligned.apk"
fi
rm -f "$out/unaligned.apk" "$out/aligned.apk" "$out/mtrain.apk.idsig"
echo "built $out/mtrain.apk ($(du -h "$out/mtrain.apk" | cut -f1))"

if (( install )); then
	"$SDK/platform-tools/adb" install -r "$out/mtrain.apk"
	if (( run )); then
		"$SDK/platform-tools/adb" shell am start -n "$APP_ID/.MtrainActivity"
	fi
fi

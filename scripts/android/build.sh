#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Builds the Android APKs (D323, D326: a plain script, no Gradle), one per ABI (D371):
# build/android/mtrain-arm64.apk (arm64-v8a) and build/android/mtrain-armv7.apk (armeabi-v7a, D367).
#   scripts/android/build.sh                  build both
#   scripts/android/build.sh --abi armeabi-v7a  build one (arm64-v8a or armeabi-v7a; may be given twice)
#   scripts/android/build.sh --install        build, then install on the phone over USB (adb); the APK for the phone's
#                                             ABI (ro.product.cpu.abi: a 32-bit Android on a 64-bit CPU says armeabi-v7a)
#   scripts/android/build.sh --run            build, install and start it
# Needs the SDK and NDK (D335): ANDROID_HOME (default /opt/android-sdk), NDK_HOME (default /opt/android-ndk), and the
# c3c fork with the android-arm target (D367, D369) as c3c.
# SDL3 and FluidSynth are downloaded once (pinned versions, checked hashes) and built into build/android/<abi>/prefix.
# Release builds (CI): MTRAIN_KEYSTORE (+ MTRAIN_KEYSTORE_PASS, MTRAIN_KEY_ALIAS, MTRAIN_KEY_PASS) signs with that key
# instead of the debug key, and the APK is not debuggable; MTRAIN_VERSION_NAME / MTRAIN_VERSION_CODE set its version.
set -euo pipefail
cd "$(dirname "$0")/../.."

install=0
run=0
abis=()
while (( $# )); do
	case $1 in
		--install) install=1 ;;
		--run) install=1; run=1 ;;
		--abi)
			[[ ${2:-} == arm64-v8a || ${2:-} == armeabi-v7a ]] || { echo "--abi: arm64-v8a or armeabi-v7a" >&2; exit 2; }
			abis+=("$2"); shift ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
	shift
done

SDK=${ANDROID_HOME:-/opt/android-sdk}
NDK=${NDK_HOME:-${ANDROID_NDK_HOME:-/opt/android-ndk}}
ADB=$SDK/platform-tools/adb
MIN_API=29     # D336: Android 10, AMidi
TARGET_API=37  # D336
TOOLS=$NDK/toolchains/llvm/prebuilt/linux-x86_64
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
PLATFORM_JAR=$(ls -d "$SDK"/platforms/android-"$TARGET_API"*/android.jar | sort -V | tail -1)
APP_ID=io.github.teero888.mtrain

SDL_VERSION=3.4.20
SDL_SHA256=f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f
FS_VERSION=2.6.3
FS_SHA256=c51ebe04c8a445f4a7dd5a86e09a27b5c5af547756574edc52fc61c88ebe8427

out=build/android
mkdir -p "$out/dl" "$out/src"

if (( install )) && (( ${#abis[@]} == 0 )); then
	# Only the phone's ABI is needed
	device_abi=$("$ADB" shell getprop ro.product.cpu.abi | tr -d '\r')
	case $device_abi in
		arm64-v8a|armeabi-v7a) abis=("$device_abi") ;;
		*) echo "the phone's ABI is '$device_abi'; mtrain is built for arm64-v8a and armeabi-v7a" >&2; exit 1 ;;
	esac
fi
(( ${#abis[@]} )) || abis=(arm64-v8a armeabi-v7a)

fetch() { # url file sha256
	if [[ ! -f $out/dl/$2 ]]; then
		echo "download $2"
		curl -fsSL -o "$out/dl/$2.part" "$1"
		mv "$out/dl/$2.part" "$out/dl/$2"
	fi
	echo "$3  $out/dl/$2" | sha256sum -c --quiet -
}

# ---- sources, unpacked once for every ABI (SDL's also holds its Java classes)
fetch "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL3-$SDL_VERSION.tar.gz" \
	"SDL3-$SDL_VERSION.tar.gz" $SDL_SHA256
[[ -d $out/src/SDL3-$SDL_VERSION ]] || tar -xzf "$out/dl/SDL3-$SDL_VERSION.tar.gz" -C "$out/src"
fetch "https://github.com/FluidSynth/fluidsynth/archive/refs/tags/v$FS_VERSION.tar.gz" \
	"fluidsynth-$FS_VERSION.tar.gz" $FS_SHA256
[[ -d $out/src/fluidsynth-$FS_VERSION ]] || tar -xzf "$out/dl/fluidsynth-$FS_VERSION.tar.gz" -C "$out/src"

# ---- Java: SDL's activity classes + ours (android/java), to classes.dex; the same for every ABI
echo "build java"
rm -rf "$out/classes" "$out/dex"
mkdir -p "$out/classes" "$out/dex"
mapfile -t java < <(find "$out/src/SDL3-$SDL_VERSION/android-project/app/src/main/java" android/java -name '*.java')
javac --release 17 -nowarn -Xlint:none -cp "$PLATFORM_JAR" -d "$out/classes" "${java[@]}" > "$out/javac.log" 2>&1 \
	|| { cat "$out/javac.log"; exit 1; }
mapfile -t classes < <(find "$out/classes" -name '*.class')
"$BT/d8" --release --min-api $MIN_API --lib "$PLATFORM_JAR" --output "$out/dex" "${classes[@]}"

# ---- resources (fonts, translations) go into the APK's assets; mtrain unpacks them on first start
# (under bundled/: on Android SDL_LoadFile looks in the app's own files first, where they are unpacked to resources/)
assets=$out/assets
rm -rf "$assets"
mkdir -p "$assets/bundled"
cp -r resources "$assets/bundled/resources"
# files.txt lists them, under a build stamp: a new APK unpacks them again.
(cd "$assets/bundled" && { echo "# build $(date +%s)"; find resources -type f ! -name '.*' | sort; } > files.txt && mv files.txt resources/)

rm -rf "$out/res-compiled"
mkdir -p "$out/res-compiled"
"$BT/aapt2" compile --dir android/res -o "$out/res-compiled/res.zip"

if [[ -n ${MTRAIN_KEYSTORE:-} ]]; then
	# The release key (passwords from the environment, never on the command line)
	export MTRAIN_KEY_PASS=${MTRAIN_KEY_PASS:-${MTRAIN_KEYSTORE_PASS:?MTRAIN_KEYSTORE_PASS is needed with MTRAIN_KEYSTORE}}
else
	keystore=$HOME/.android/debug.keystore
	if [[ ! -f $keystore ]]; then
		mkdir -p "$(dirname "$keystore")"
		keytool -genkeypair -keystore "$keystore" -storepass android -keypass android -alias androiddebugkey \
			-keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Android Debug,O=Android,C=US" > /dev/null 2>&1
	fi
fi

build_abi() { # abi
	local abi=$1 triple clang_triple c3_target name
	case $abi in
		arm64-v8a)   triple=aarch64-linux-android;    clang_triple=aarch64-linux-android
		             c3_target=mtrain-android;     name=mtrain-arm64 ;;
		armeabi-v7a) triple=arm-linux-androideabi;    clang_triple=armv7a-linux-androideabi
		             c3_target=mtrain-android-arm; name=mtrain-armv7 ;;
	esac
	local cc=$TOOLS/bin/$clang_triple$MIN_API-clang
	local dir=$out/$abi
	local prefix=$dir/prefix
	mkdir -p "$prefix/lib"
	local cmake_android=(-G Ninja -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI="$abi"
	                     -DANDROID_PLATFORM=android-$MIN_API -DANDROID_STL=c++_shared -DCMAKE_BUILD_TYPE=Release)

	# ---- SDL3 (D324)
	if [[ ! -f $prefix/lib/libSDL3.so ]]; then
		echo "build SDL3 $SDL_VERSION ($abi)"
		rm -rf "$dir/sdl3-build"
		cmake -S "$out/src/SDL3-$SDL_VERSION" -B "$dir/sdl3-build" "${cmake_android[@]}" -DSDL_SHARED=ON -DSDL_STATIC=OFF \
			-DSDL_TEST_LIBRARY=OFF -DCMAKE_INSTALL_PREFIX="$PWD/$prefix" > "$dir/sdl3-cmake.log"
		cmake --build "$dir/sdl3-build" > "$dir/sdl3-build.log"
		cmake --install "$dir/sdl3-build" > /dev/null
	fi

	# ---- FluidSynth (D03), without glib (osal=cpp11) and without its own audio drivers (miniaudio plays)
	if [[ ! -f $prefix/lib/libfluidsynth.so ]]; then
		echo "build FluidSynth $FS_VERSION ($abi)"
		rm -rf "$dir/fs-build"
		local off=() o
		for o in alsa aufile dbus ipv6 jack ladspa libsndfile midishare opensles oboe network oss sdl3 pulseaudio pipewire \
		         readline openmp native-dls signalsmith systemd; do
			off+=("-Denable-$o=OFF")
		done
		cmake -S "$out/src/fluidsynth-$FS_VERSION" -B "$dir/fs-build" "${cmake_android[@]}" -Dosal=cpp11 \
			-DBUILD_SHARED_LIBS=ON "${off[@]}" > "$dir/fs-cmake.log"
		cmake --build "$dir/fs-build" --target libfluidsynth > "$dir/fs-build.log"
		cp "$dir/fs-build/src/libfluidsynth.so" "$prefix/lib/"
	fi

	# ---- mtrain: c3c builds a static library (C3 + csrc + miniaudio/stb), the NDK's clang links libmain.so
	echo "build mtrain ($abi)"
	c3c build "$c3_target" --android-ndk "$NDK" --android-api $MIN_API --cc "$cc" > "$dir/c3c.log" 2>&1 \
		|| { cat "$dir/c3c.log"; exit 1; }
	local stage=$dir/stage
	rm -rf "$stage"
	mkdir -p "$stage/lib/$abi"
	"$cc" -shared -o "$stage/lib/$abi/libmain.so" -Wl,--whole-archive "build/$c3_target.a" -Wl,--no-whole-archive \
		-L"$prefix/lib" -lSDL3 -lfluidsynth -lamidi -landroid -llog -lGLESv3 -lm -ldl \
		-Wl,-soname,libmain.so -Wl,-z,defs -Wl,--gc-sections -Wl,-z,max-page-size=16384
	cp "$prefix/lib/libSDL3.so" "$prefix/lib/libfluidsynth.so" "$TOOLS/sysroot/usr/lib/$triple/libc++_shared.so" \
		"$stage/lib/$abi/"
	local so
	for so in "$stage/lib/$abi"/*.so; do "$TOOLS/bin/llvm-strip" --strip-unneeded "$so"; done

	# ---- APK: manifest + icon (aapt2), dex, native libraries (stored uncompressed, page-aligned), signed
	echo "package $name.apk"
	# --debug-mode (without a release key): a debug build, so adb run-as can look at mtrain's files
	local link_args=(--min-sdk-version $MIN_API --target-sdk-version $TARGET_API)
	[[ -z ${MTRAIN_KEYSTORE:-} ]] && link_args+=(--debug-mode)
	[[ -n ${MTRAIN_VERSION_NAME:-} ]] && link_args+=(--version-name "$MTRAIN_VERSION_NAME")
	[[ -n ${MTRAIN_VERSION_CODE:-} ]] && link_args+=(--version-code "$MTRAIN_VERSION_CODE")
	[[ -n ${MTRAIN_VERSION_NAME:-}${MTRAIN_VERSION_CODE:-} ]] && link_args+=(--replace-version) # over the manifest's
	"$BT/aapt2" link -o "$dir/unaligned.apk" -I "$PLATFORM_JAR" --manifest android/AndroidManifest.xml "${link_args[@]}" \
		-A "$assets" "$out/res-compiled/res.zip"
	cp "$out/dex/classes.dex" "$stage/"
	(cd "$stage" && zip -q -0 -r ../unaligned.apk lib && zip -q -r ../unaligned.apk classes.dex)
	"$BT/zipalign" -f -P 16 4 "$dir/unaligned.apk" "$dir/aligned.apk"
	if [[ -n ${MTRAIN_KEYSTORE:-} ]]; then
		"$BT/apksigner" sign --ks "$MTRAIN_KEYSTORE" --ks-key-alias "${MTRAIN_KEY_ALIAS:-mtrain}" \
			--ks-pass env:MTRAIN_KEYSTORE_PASS --key-pass env:MTRAIN_KEY_PASS --out "$out/$name.apk" "$dir/aligned.apk"
	else
		"$BT/apksigner" sign --ks "$keystore" --ks-pass pass:android --key-pass pass:android --out "$out/$name.apk" \
			"$dir/aligned.apk"
	fi
	rm -f "$dir/unaligned.apk" "$dir/aligned.apk" "$out/$name.apk.idsig"
	echo "built $out/$name.apk ($(du -h "$out/$name.apk" | cut -f1))"
	last_apk=$out/$name.apk
}

for abi in "${abis[@]}"; do build_abi "$abi"; done

if (( install )); then
	"$ADB" install -r "$last_apk"
	if (( run )); then
		"$ADB" shell am start -n "$APP_ID/.MtrainActivity"
	fi
fi

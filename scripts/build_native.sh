#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Kevin Coughlin
#
# SPDX-License-Identifier: MIT
#
# Builds the DevicePowerNative GDExtension and the host test of its power
# mapping.
#
#   scripts/build_native.sh
#
# On Linux it builds the Linux and Windows libraries, and needs g++, scons,
# and the MinGW cross compiler x86_64-w64-mingw32-g++. On macOS it builds the
# universal (x86_64 + arm64) macOS library, and needs the Xcode command line
# tools and scons. With NATIVE_PLATFORM=ios on macOS it builds the iOS
# library instead, for devices (arm64) and the Simulator (x86_64 + arm64),
# one xcframework per target; that needs full Xcode with the iOS SDKs. On
# Windows (Git Bash) it builds the Windows library with MSVC for
# NATIVE_ARCH (x86_64 unless set; arm64 on an Arm machine), and needs
# Visual Studio's C++ tools, scons, and a g++ or clang++ for the mapping
# test. godot-cpp is cloned into native/.godot-cpp unless GODOT_CPP points at a
# checkout. Libraries are installed into addons/device_power/bin/native/,
# which is gitignored. Single precision, api_version 4.7.

set -euo pipefail
# Ignore an inherited CDPATH when resolving the repository root.
unset CDPATH

# Keep relative temporary paths anchored to the caller across directory changes.
if [[ -n "${TMPDIR:-}" && "${TMPDIR}" != /* && ! "${TMPDIR}" =~ ^[A-Za-z]:[\\/] ]]; then
	export TMPDIR="${PWD}/${TMPDIR}"
fi

# Anchor a relative GODOT_CPP override to the caller's working directory
# before changing into the repo root or native/.
if [[ -n "${GODOT_CPP:-}" && "${GODOT_CPP}" != /* && ! "${GODOT_CPP}" =~ ^[A-Za-z]:[\\/] ]]; then
	GODOT_CPP="${PWD}/${GODOT_CPP}"
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

export PATH="${HOME}/.local/bin:${PATH}"

step() {
	echo
	echo "==> $*"
}

HOST="$(uname -s)"
case "${HOST}" in
MINGW* | MSYS* | CYGWIN*) HOST="Windows" ;;
esac

step "power-status mapping"
host_cxx=""
for candidate in g++ clang++; do
	if command -v "${candidate}" >/dev/null 2>&1; then
		host_cxx="${candidate}"
		break
	fi
done
if [[ -z "${host_cxx}" ]]; then
	echo "g++ or clang++ is required for the power-status mapping test." >&2
	exit 1
fi
# The .exe suffix lets Windows run it; elsewhere it is only a name.
mapping_dir="$(mktemp -d)"
trap 'rm -rf "${mapping_dir:-}"' EXIT
mapping_test="${mapping_dir}/test_power_status.exe"
"${host_cxx}" -std=c++17 -Wall -Wextra -Werror -I native/src \
	native/src/power_status.cpp native/tests/test_power_status.cpp \
	-o "${mapping_test}"
"${mapping_test}"
rm -rf "${mapping_dir}"
mapping_dir=""

if ! command -v scons >/dev/null 2>&1; then
	echo "scons is required (https://scons.org)." >&2
	exit 1
fi
if [[ "${HOST}" != "Darwin" && "${HOST}" != "Windows" ]] && ! command -v x86_64-w64-mingw32-g++ >/dev/null 2>&1; then
	echo "x86_64-w64-mingw32-g++ is required to cross-compile the Windows library." >&2
	exit 1
fi

GODOT_CPP="${GODOT_CPP:-${REPO_ROOT}/native/.godot-cpp}"
if [[ ! -f "${GODOT_CPP}/SConstruct" ]]; then
	step "clone godot-cpp"
	git clone --depth 1 https://github.com/godotengine/godot-cpp.git "${GODOT_CPP}"
fi
export GODOT_CPP

step "GDExtension (api 4.7, single precision)"
cd "${REPO_ROOT}/native"
if [[ "${HOST}" == "Darwin" ]]; then
	jobs="$(sysctl -n hw.ncpu)"
elif [[ "${HOST}" == "Windows" ]]; then
	jobs="${NUMBER_OF_PROCESSORS:-2}"
else
	jobs="$(nproc)"
fi
NATIVE_PLATFORM="${NATIVE_PLATFORM:-}"
if [[ "${NATIVE_PLATFORM}" == "ios" && "${HOST}" != "Darwin" ]]; then
	echo "NATIVE_PLATFORM=ios needs macOS and Xcode." >&2
	exit 1
fi
for target in template_debug template_release; do
	if [[ "${NATIVE_PLATFORM}" == "ios" ]]; then
		scons platform=ios "target=${target}" arch=arm64 ios_simulator=no api_version=4.7 "-j${jobs}"
		scons platform=ios "target=${target}" arch=universal ios_simulator=yes api_version=4.7 "-j${jobs}"
		# One xcframework per target, holding the device and Simulator dylibs.
		xcframework="bin/libdevice_power.ios.${target}.xcframework"
		rm -rf "${xcframework}"
		xcodebuild -create-xcframework \
			-library "bin/libdevice_power.ios.${target}.arm64.dylib" \
			-library "bin/libdevice_power.ios.${target}.universal.simulator.dylib" \
			-output "${xcframework}"
	elif [[ "${HOST}" == "Darwin" ]]; then
		scons platform=macos "target=${target}" arch=universal api_version=4.7 "-j${jobs}"
	elif [[ "${HOST}" == "Windows" ]]; then
		scons platform=windows "target=${target}" "arch=${NATIVE_ARCH:-x86_64}" api_version=4.7 "-j${jobs}"
	else
		scons platform=linux "target=${target}" arch=x86_64 api_version=4.7 "-j${jobs}"
		scons platform=windows "target=${target}" arch=x86_64 api_version=4.7 "-j${jobs}"
	fi
done

step "install into the addon"
dest="${REPO_ROOT}/addons/device_power/bin/native"
rm -rf "${dest}"
mkdir -p "${dest}"
shopt -s nullglob
if [[ "${NATIVE_PLATFORM}" == "ios" ]]; then
	libs=(bin/libdevice_power.ios.*.xcframework)
else
	# Only the libraries: MSVC also leaves .lib, .exp and .pdb files next to
	# them, and the iOS dylibs ship only inside their xcframeworks.
	libs=()
	for lib in bin/libdevice_power.*.so bin/libdevice_power.*.dll bin/libdevice_power.*.dylib; do
		[[ "${lib}" == *.ios.* ]] && continue
		libs+=("${lib}")
	done
fi
if [[ ${#libs[@]} -eq 0 ]]; then
	echo "no GDExtension libraries were built" >&2
	exit 1
fi
cp -R "${libs[@]}" "${dest}/"

gdextension="${dest}/device_power_native.gdextension"
{
	echo "[configuration]"
	echo "entry_symbol = \"device_power_library_init\""
	echo "compatibility_minimum = \"4.7\""
	echo
	echo "[libraries]"
	for lib in "${libs[@]}"; do
		base="$(basename "${lib}")"
		core="${base#libdevice_power.}"
		core="${core%.so}"
		core="${core%.dll}"
		core="${core%.dylib}"
		core="${core%.xcframework}"
		platform="${core%%.*}"
		rest="${core#*.}"
		target="${rest%%.*}"
		arch="${rest#*.}"
		build="debug"
		if [[ "${target}" == "template_release" ]]; then
			build="release"
		fi
		if [[ "${platform}" == "ios" ]]; then
			# The xcframework holds every iOS slice: no arch tag to match.
			printf '%s.%s = "%s"\n' "${platform}" "${build}" "${base}"
		elif [[ "${arch}" == "universal" ]]; then
			# One binary for both Mac architectures: no arch tag to match.
			printf '%s.%s = "%s"\n' "${platform}" "${build}" "${base}"
		else
			printf '%s.%s.%s = "%s"\n' "${platform}" "${build}" "${arch}" "${base}"
		fi
	done
} >"${gdextension}"

echo "installed:"
find "${dest}" -type f -print

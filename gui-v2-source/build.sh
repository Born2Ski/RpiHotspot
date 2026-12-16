#!/bin/sh
#
# Builds the gui-v2 UI plugins of this package from their QML pages:
#   gui-v2/RpiHotspot.json         gui-v2 v1.4.4 and later
#   gui-v2/RpiHotspot_GuiV13.json  gui-v2 v1.3.22 to v1.4.2
#
# gui-v2 reads both and loads the one for its version. They need different
# names: of two plugins with the same name it ignores the second.
#
# Uses the gui-v2 plugin compiler of Victron Energy: tools/gui-v2-plugin-compiler.py
# from the gui-v2 repository, v1.4.4 or later. It needs the Qt 6 tools rcc,
# lupdate and lrelease in PATH.
#
# usage: gui-v2-source/build.sh <path to gui-v2-plugin-compiler.py>

set -e

compiler=${1:?usage: $0 <path to gui-v2-plugin-compiler.py>}
compiler=$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")
src=$(cd "$(dirname "$0")" && pwd)
pkg=${src%/*}
version=$(sed 's/^v//' "$pkg/version")
build=$src/.build

rm -rf "$build"
trap 'rm -rf "$build"' EXIT
mkdir -p "$pkg/gui-v2"

# build_plugin <name> <version options>
build_plugin() {
	name=$1
	shift
	# the compiler bundles every .qml file of the current directory, which must
	# have the name of the plugin
	mkdir -p "$build/$name"
	cp "$src/$name"/*.qml "$build/$name/"
	(cd "$build/$name" && python3 "$compiler" --name "$name" --version "$version" \
		--settings RpiHotspot_PageSettings.qml "$@")
	cp "$build/$name/$name.json" "$pkg/gui-v2/$name.json"
	echo "built $pkg/gui-v2/$name.json"
}

build_plugin RpiHotspot --min-required-version v1.4.4
build_plugin RpiHotspot_GuiV13 --min-required-version v1.3.22 --max-required-version v1.4.2

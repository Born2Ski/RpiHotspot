#!/bin/sh
#
# Builds gui-v2/RpiHotspot.json, the gui-v2 UI plugin of this package, from the
# QML pages in gui-v2-source/RpiHotspot.
#
# Uses the gui-v2 plugin compiler of Victron Energy: gui-v2-plugin-compiler.py
# from the gui-v2 repository (tools/) or the gui-v2 package
# (/opt/victronenergy/gui-v2). It needs the Qt 6 tools rcc, lupdate and
# lrelease in PATH.
#
# usage: gui-v2-source/build.sh <path to gui-v2-plugin-compiler.py>

set -e

compiler=${1:?usage: $0 <path to gui-v2-plugin-compiler.py>}
compiler=$(cd "$(dirname "$compiler")" && pwd)/$(basename "$compiler")
src=$(cd "$(dirname "$0")" && pwd)
pkg=${src%/*}
version=$(sed 's/^v//' "$pkg/version")
build=$src/.build

# the compiler bundles every .qml file of the current directory, which must
# have the name of the plugin
rm -rf "$build"
trap 'rm -rf "$build"' EXIT
mkdir -p "$build/RpiHotspot"
cp "$src"/RpiHotspot/*.qml "$build/RpiHotspot/"
cd "$build/RpiHotspot"

python3 "$compiler" \
	--name RpiHotspot \
	--version "$version" \
	--min-required-version v1.3.22 \
	--settings RpiHotspot_PageSettings.qml

mkdir -p "$pkg/gui-v2"
cp RpiHotspot.json "$pkg/gui-v2/RpiHotspot.json"
echo "built $pkg/gui-v2/RpiHotspot.json"

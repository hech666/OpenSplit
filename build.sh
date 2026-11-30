#!/bin/sh
set -eu
cd "$(dirname "$0")"
case "${1:-roothide}" in
  roothide) ;;
  *) echo 'Only native RootHide arm64e is supported' >&2; exit 2 ;;
esac
: "${THEOS:?Set THEOS to a native roothide/theos checkout}"
python3 tools/verify.py --source
python3 tools/doctor.py --require-build
# No install/respring target, and no cloud trigger in this script.
make THEOS_PACKAGE_SCHEME=roothide clean
# Resolve Apple tools from the selected Xcode; do not inherit a Linux/old ABI compiler.
AxsOpenSplit_CC=$(xcrun --find clang)
AxsOpenSplit_CXX=$(xcrun --find clang++)
make -j"${JOBS:-2}" THEOS_PACKAGE_SCHEME=roothide FINALPACKAGE=1 \
    TARGET_CC="$AxsOpenSplit_CC" TARGET_CXX="$AxsOpenSplit_CXX" TARGET_LD="$AxsOpenSplit_CC" package
python3 tools/verify.py --packages

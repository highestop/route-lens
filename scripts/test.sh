#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
toolchain_usr="$(dirname "$(dirname "$(xcrun --find swiftc)")")"
macro_path="$toolchain_usr/lib/swift/host/plugins/testing"
testing_frameworks="$toolchain_usr/../Library/Developer/Frameworks"
testing_flags=()
# Standalone CLT releases may omit their own test framework/plugin paths.
if [[ -d "$testing_frameworks/Testing.framework" ]]; then
  testing_flags+=(-Xswiftc -F -Xswiftc "$testing_frameworks"
                  -Xlinker -F -Xlinker "$testing_frameworks"
                  -Xlinker -rpath -Xlinker "$testing_frameworks")
fi
if [[ -d "$macro_path" ]]; then
  testing_flags+=(-Xswiftc -plugin-path -Xswiftc "$macro_path")
fi
python3 -B Tests/test_tools_security.py
swift test --build-system native "${testing_flags[@]}" "$@"

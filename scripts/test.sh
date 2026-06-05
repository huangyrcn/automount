#!/bin/bash
# Run AutoMount's Swift Testing suite under CommandLineTools (no full Xcode).
#
# WHY THIS SCRIPT EXISTS:
# This machine has only CommandLineTools, which DOES ship Testing.framework at
# /Library/Developer/CommandLineTools/Library/Developer/Frameworks, but SwiftPM
# does not put it on the search/runtime path by default. The flags below add the
# framework search path plus the two rpaths the test bundle needs at runtime
# (Testing.framework and lib_TestingInterop.dylib).
#
# CRITICAL: these MUST be passed on the `swift test` COMMAND LINE, not baked into
# Package.swift via unsafeFlags. Manifest unsafeFlags apply at build time only;
# the swiftpm-testing-helper that actually LOADS and RUNS the bundle would then
# fail to find the framework and SILENTLY skip execution while returning exit 0
# (a false green). CLI -Xswiftc/-Xlinker flags are forwarded to that helper, so
# the tests actually run and the exit code is honest.
set -euo pipefail

FW="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
INTEROP="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

exec swift test \
  -Xswiftc -F -Xswiftc "$FW" \
  -Xlinker -F -Xlinker "$FW" \
  -Xlinker -rpath -Xlinker "$FW" \
  -Xlinker -rpath -Xlinker "$INTEROP" \
  "$@"

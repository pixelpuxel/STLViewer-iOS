#!/bin/bash
# Read-only network contracts against real Swift sources, without a Simulator.
# No Bambu account, SDK identity or physical printer is needed for these tests.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
output="$PWD/build/native-network-host"
mkdir -p "$output"
platform="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -swift-version 5 -sdk "$sdk" -emit-library -emit-module -enable-testing \
  -module-name STLViewer STLViewer/BambuCloudClient.swift STLViewer/BambuTelemetry.swift \
  -o "$output/libSTLViewer.dylib" -emit-module-path "$output/STLViewer.swiftmodule"
cat > "$output/main.swift" <<'SWIFT'
import XCTest
import Darwin
@testable import STLViewer
let suite=XCTestSuite(name:"Native Bambu network contracts")
suite.addTest(BambuTelemetryTests.defaultTestSuite)
suite.addTest(BambuCloudTests.defaultTestSuite)
let expected=suite.testCaseCount
guard expected>=12 else {print("Missing network contract tests");exit(2)}
suite.run()
guard let result=suite.testRun,result.executionCount==expected else {print("Not all tests executed");exit(2)}
print("HOST_CONTRACT_TESTS executed=\(result.executionCount) failures=\(result.totalFailureCount)")
exit(result.hasSucceeded ? 0:1)
SWIFT
xcrun swiftc -swift-version 5 -sdk "$sdk" -F "$platform/Library/Frameworks" \
  -I "$platform/usr/lib" -L "$platform/usr/lib" -framework XCTest \
  -I "$output" -L "$output" -lSTLViewer \
  -Xlinker -rpath -Xlinker "$output" \
  -Xlinker -rpath -Xlinker "$platform/Library/Frameworks" \
  -Xlinker -rpath -Xlinker "$platform/usr/lib" \
  STLViewerTests/BambuTelemetryTests.swift STLViewerTests/BambuCloudTests.swift \
  "$output/main.swift" -o "$output/contracts"
"$output/contracts"

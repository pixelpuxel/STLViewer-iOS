#!/bin/zsh
# Real Files -> system share sheet -> extension -> main app -> relaunch test.
# Use an already booted, available simulator. Do not disable code signing:
# simulator App Group access needs the simulated entitlements in the executable.
set -eu
if [[ $# -ne 1 ]]; then
  echo 'Usage: scripts/test-share-flow.sh SIMULATOR_UUID' >&2
  exit 2
fi
cd "${0:A:h:h}"
share_qa_device="$1"
share_qa_derived='build/share-e2e'
share_qa_result="build/Share-E2E-$(date +%Y%m%d-%H%M%S).xcresult"
xcodebuild build-for-testing -project STLViewer.xcodeproj -scheme STLViewer \
  -destination "platform=iOS Simulator,id=$share_qa_device" \
  -derivedDataPath "$share_qa_derived" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
xcrun simctl install "$share_qa_device" "$share_qa_derived/Build/Products/Debug-iphonesimulator/STLViewer.app"
python3 scripts/seed-share-test.py "$share_qa_device"
xcodebuild test-without-building -project STLViewer.xcodeproj -scheme STLViewer \
  -destination "platform=iOS Simulator,id=$share_qa_device" \
  -derivedDataPath "$share_qa_derived" -resultBundlePath "$share_qa_result" \
  -parallel-testing-enabled NO \
  -only-testing:STLViewerUITests/ViewerUITests/testSTLShareFromFiles \
  CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-

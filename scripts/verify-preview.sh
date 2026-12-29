#!/usr/bin/env bash
# Verify the release decision using the Info.plist inside the unsigned iPhone download.
set -euo pipefail
cd "$(dirname "$0")/.."
ipa="${1:-build/release/Eden-iOS-unsigned.ipa}"
test -f "$ipa" || { echo "Pass the path to the Eden preview IPA."; exit 1; }
mkdir -p build/acceptance
unzip -p "$ipa" 'Payload/RelayMockups.app/Info.plist' >build/acceptance/Info.plist
test "$(plutil -extract LifePublic raw build/acceptance/Info.plist)" = YES
test -z "$(plutil -extract LifeServerURL raw build/acceptance/Info.plist)"
test -z "$(plutil -extract LifeDoseCalculator raw build/acceptance/Info.plist)"
cat >build/acceptance/main.swift <<'SWIFT'
import Foundation

precondition(Variant.current == .c)
precondition(Variant.current.appName == "Eden")
precondition(AppIdentity.isPublic)
precondition(!Variant.current.usesLiveData)
precondition(LaunchArgs.all.isEmpty)
print("PASS: the public build has no private server configuration and ignores debug launch options.")
SWIFT
swiftc -D LIFE_PUBLIC RelayMockups/App/Variant.swift build/acceptance/main.swift \
  -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker build/acceptance/Info.plist \
  -o build/acceptance/eden-check
build/acceptance/eden-check --variant a --reset

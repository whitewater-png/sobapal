#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/ai-check.XXXXXXXX")
for t in profiles policy keys client hub; do
  files=(Sources/AIProfiles.swift)
  case $t in
    policy) files+=(Sources/AIPolicy.swift);;
    keys) files+=(Sources/AIPolicy.swift Sources/AIKeys.swift);;
    client) files+=(Sources/AIClient.swift);;
    hub) files+=(Sources/AIPolicy.swift Sources/AIKeys.swift Sources/AIClient.swift Sources/AIHub.swift tools/studio_stub.swift);;
  esac
  swiftc -parse-as-library -target arm64-apple-macos13.0 "${files[@]}" "tools/test_ai_$t.swift" -o "$T/$t"
  "$T/$t"
done

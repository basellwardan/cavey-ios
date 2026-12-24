#!/bin/bash
# Picks Xcode 26 and generates the project. With "sim", also starts booting an iPhone.
set -euo pipefail
XC=$(ls -d /Applications/Xcode_26*.app | grep -vi beta | sort -V | tail -1)
sudo xcode-select -s "$XC/Contents/Developer"
xcodebuild -version

# The official release, checked against its published fingerprint. Homebrew needs
# ten minutes for the same tool on GitHub's Intel Macs.
T=$(mktemp -d)
curl -fsSL --retry 6 --retry-all-errors --connect-timeout 20 -o "$T/x.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $T/x.zip" | shasum -a 256 -c -
unzip -q "$T/x.zip" -d "$T"
"$T/xcodegen/bin/xcodegen" generate

# Last, because a booting simulator keeps the whole machine busy.
if [ "${1:-}" = sim ]; then
  UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
d = json.load(sys.stdin)["devices"]
c = sorted([(rt, x) for rt, xs in d.items() if "iOS" in rt for x in xs if x["name"].startswith("iPhone")], key=lambda t: t[0])
pro = [x for _, x in c if "Pro" in x["name"] and "Max" not in x["name"]]
print((pro or [x for _, x in c])[-1]["udid"])
')
  echo "UDID=$UDID" >> "$GITHUB_ENV"
  xcrun simctl boot "$UDID"
fi

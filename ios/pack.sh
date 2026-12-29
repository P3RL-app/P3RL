#!/bin/bash
# P3RL.app -> P3RL.ipa. The apps are not signed for anyone yet, but they say that they share a folder, so the tools that sign them ask Apple for it.
set -e
here="$(cd "$(dirname "$0")" && pwd)"
rm -rf Payload && mkdir Payload && cp -R "$1" Payload/
codesign --force --sign - --entitlements "$here/P3RL.entitlements" Payload/P3RL.app/PlugIns/P3RLWidgets.appex
codesign --force --sign - --entitlements "$here/P3RL.entitlements" Payload/P3RL.app
codesign -d --entitlements - Payload/P3RL.app/PlugIns/P3RLWidgets.appex Payload/P3RL.app
rm -f P3RL.ipa && zip -qry P3RL.ipa Payload

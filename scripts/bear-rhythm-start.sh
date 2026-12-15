#!/bin/sh
set -eu
root="${1:?missing emacs directory}"
src="$root/scripts/bear-rhythm"
app="$root/var/bear-rhythm/BearRhythm.app"
bin="$app/Contents/MacOS/bear-rhythm"
if [ ! -x "$bin" ] || [ "$src/SystemAudioTap.swift" -nt "$bin" ] || [ "$src/main.swift" -nt "$bin" ]; then
  mkdir -p "$app/Contents/MacOS" "$root/var/bear-rhythm/module-cache"
  cp "$src/Info.plist" "$app/Contents/Info.plist"
  /usr/bin/swiftc -module-cache-path "$root/var/bear-rhythm/module-cache" -O "$src/SystemAudioTap.swift" "$src/main.swift" -o "$bin.tmp" >&2
  mv "$bin.tmp" "$bin"
  /usr/bin/codesign --force --deep --sign - "$app" >&2
fi
exec "$bin" --emit-interval-ms 100 --silence-timeout-s 8

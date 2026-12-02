#!/usr/bin/env bash
# Checks that everyone can use an AppImage, not only the user who built it (D82): inside it, every
# directory must be listable and every file readable by everyone, every program (a file its owner
# may run) must be runnable by everyone, and AppRun, which the AppImage starts first, must be a
# program everyone can read and run. appimagetool refuses only some of these problems, and only in
# its builds since late October 2026 (the release pins an earlier one); the linuxdeploy that
# cargo-packager runs can fall back to an older appimagetool that checks nothing. The modes are read as the AppImage stores them:
# unsquashfs (squashfs-tools) restores every one, while the AppImage's own --appimage-extract
# gives every directory mode 0700. The AppImage itself is run once, to print where its file
# system starts (--appimage-offset), so the check must run on the AppImage's architecture.
#
# Usage: scripts/release/check-appimage.sh FILE.AppImage
# Exit status: 0 when everyone can use it, 1 when not, 2 when its file system cannot be read.
set -euo pipefail

if [ $# -ne 1 ]; then
  echo "usage: $0 FILE.AppImage" >&2
  exit 2
fi
appimage=$1
tmp=$(mktemp -d)
# Read-only directories (mode 0555 passes) are made writable again so that they can be removed; a
# failed clean-up is reported but does not change the verdict.
trap 'chmod -R u+w -- "$tmp" 2> /dev/null; rm -rf -- "$tmp" || true' EXIT

if ! offset=$("$(realpath -- "$appimage")" --appimage-offset) ||
  ! unsquashfs -quiet -no-progress -no-xattrs -dest "$tmp/AppDir" -offset "$offset" "$appimage" \
    > /dev/null; then
  echo "$appimage: error: cannot read the file system inside it" >&2
  exit 2
fi
cd "$tmp/AppDir"
problems=$(find . ! -path ./AppRun \( \
  \( -type d ! -perm -0555 -printf '%p: mode %m; everyone must be able to list it\n' \) -o \
  \( -type f ! -perm -0444 -printf '%p: mode %m; everyone must be able to read it\n' \) -o \
  \( -type f -perm -0100 ! -perm -0111 -printf '%p: mode %m; everyone must be able to run it\n' \) \))
if [ -z "$(find -L ./AppRun -maxdepth 0 -type f -perm -0555 2> /dev/null)" ]; then
  if mode=$(stat -L -c %a ./AppRun 2> /dev/null); then
    problems+="${problems:+$'\n'}./AppRun: mode $mode; it must be a program everyone can read and run"
  else
    problems+="${problems:+$'\n'}./AppRun: missing (or a broken symbolic link)"
  fi
fi
if [ -n "$problems" ]; then
  echo "$appimage: error: other users could not use it:" >&2
  echo "$problems" >&2
  exit 1
fi
echo "$appimage: everyone can list every directory, read every file and run every program"

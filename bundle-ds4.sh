#!/bin/sh
# Puts ds4, built from its own repository at the commit in DS4_COMMIT, in the folder
# given. The copy works on every Mac with Apple silicon and macOS 15 or later.
# Its code stays in ".build", which Git ignores.
set -eu
to=$1
cd "$(dirname "$0")"
commit=$(cat DS4_COMMIT)
code=.build/ds4/$commit
if [ ! -x "$code/ds4-server" ]; then
  rm -rf "$code"
  mkdir -p "$code"
  git -C "$code" init -q
  git -C "$code" fetch -q --depth 1 https://github.com/antirez/ds4.git "$commit"
  git -C "$code" checkout -q FETCH_HEAD
  MACOSX_DEPLOYMENT_TARGET=15.0 make -C "$code" -j4 NATIVE_CPU_FLAG=-mcpu=apple-m1 DEBUG_FLAGS= ds4-server > "$code/build.log" 2>&1 \
    || { tail -20 "$code/build.log"; rm -f "$code/ds4-server"; exit 1; }
fi
rm -rf "$to"
mkdir -p "$to/metal"
cp "$code/ds4-server" "$code/LICENSE" "$to/"
cp "$code"/metal/*.metal "$code"/metal/*.h "$to/metal/"

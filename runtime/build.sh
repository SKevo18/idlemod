#!/bin/sh
# Builds the runtime for 32-bit Windows games into internal/launch/runtime, from where the app embeds it.
#
# Needs i686-w64-mingw32-gcc. LuaJIT's build also runs two small 32-bit helper programs. On Linux they are native
# programs (package gcc-multilib). macOS cannot run 32-bit code, so there they are Windows programs, and WINE is the
# command that starts them, for example:
#
#   WINE=/path/to/wine runtime/build.sh
set -eu

LUAJIT_COMMIT=b82d612fe6d4d9901e63cb9fb9d7ddd201b03180
MINHOOK_COMMIT=e1a9a8dc1cb777e789fe310bdf11928f86dbc81a
CROSS=i686-w64-mingw32-

cd "$(dirname "$0")"
OUT=../internal/launch/runtime
DEPS=../build/deps
mkdir -p "$OUT" "$DEPS"

fetch() {
    [ "$(git -C "$DEPS/$1" rev-parse HEAD 2>/dev/null)" = "$3" ] && return
    rm -rf "${DEPS:?}/$1"
    git init -q "$DEPS/$1"
    git -C "$DEPS/$1" fetch -q --depth 1 "$2" "$3"
    git -C "$DEPS/$1" checkout -q FETCH_HEAD
}
fetch luajit https://github.com/LuaJIT/LuaJIT "$LUAJIT_COMMIT"
fetch minhook https://github.com/TsudaKageyu/minhook "$MINHOOK_COMMIT"

if [ "$(uname -s)" = Linux ]; then
    HOST_CC="gcc -m32" EXE="" RUN=""
else
    HOST_CC="${CROSS}gcc" EXE=.exe RUN="${WINE:-}"
fi
if [ ! -f "$DEPS/luajit/src/libluajit.a" ]; then
    make -C "$DEPS/luajit/src" -j1 libluajit.a \
        TARGET_CFLAGS=-Dfopen=restomod_fopen HOST_SYS="$(uname -s)" HOST_CC="$HOST_CC" CROSS="$CROSS" CC=gcc TARGET_SYS=Windows BUILDMODE=static \
        MINILUA_T="host/minilua$EXE" MINILUA_X="$RUN host/minilua$EXE" \
        BUILDVM_T="host/buildvm$EXE" BUILDVM_X="$RUN host/buildvm$EXE"
fi

# Direct3D 8 and 9 set the older floating point unit to a low precision, so the runtime uses SSE2 like LuaJIT. SSE2 needs
# an aligned stack, which old games do not have when they call a hook.
FLAGS="-std=gnu11 -O2 -msse2 -mfpmath=sse -mstackrealign -Wall -Wextra -static -s"
"${CROSS}gcc" $FLAGS -municode -o "$OUT/restomod-launch.exe" launch.c
"${CROSS}gcc" $FLAGS -shared -o "$OUT/restomod-runtime.dll" \
    -I"$DEPS/luajit/src" -I"$DEPS/minhook/include" \
    src/*.c "$DEPS"/minhook/src/*.c "$DEPS"/minhook/src/hde/hde32.c "$DEPS/luajit/src/libluajit.a" -ladvapi32 -lgdi32 -luser32 -lws2_32 -lwinhttp

"${CROSS}gcc" $FLAGS -municode -DRESTOMOD_CHECK -Wl,--image-base,0x20000000 -o "$DEPS/check.exe" \
    -Isrc -I"$DEPS/luajit/src" -I"$DEPS/minhook/include" \
    test/check.c src/*.c "$DEPS"/minhook/src/*.c "$DEPS"/minhook/src/hde/hde32.c "$DEPS/luajit/src/libluajit.a" \
    -ladvapi32 -lgdi32 -luser32 -lws2_32 -lwinhttp
rm -rf "$DEPS/lua" && cp -R lua "$DEPS/lua"

rm -rf "$OUT/lua" "$OUT/licenses"
cp -R lua "$OUT/lua"
mkdir "$OUT/licenses"
cp "$DEPS/luajit/COPYRIGHT" "$OUT/licenses/LuaJIT.txt"
cp "$DEPS/minhook/LICENSE.txt" "$OUT/licenses/MinHook.txt"
echo "built $OUT"

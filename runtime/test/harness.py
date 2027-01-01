#!/usr/bin/env python3
"""Runs a game with the runtime where nobody sees or hears it, and runs Lua code inside.

    harness.py start NAME path/to/game.exe [mod folder]...   start a game under a name
    harness.py lua NAME 'print(restomod.game.name)'           run code, see remote/init.lua for what it can do
    harness.py shot NAME picture.png                         save what the game shows
    harness.py log NAME                                      print the log of the runtime
    harness.py stop NAME

RESTOMOD_TEST_WINE is a Wine program, and RESTOMOD_TEST_PREFIX a prefix that tests may change. Several games can run at
once, each on a desktop of its own. Each one gets its own copy of the runtime, so a new build does not disturb it.
RESTOMOD_* variables reach the scripts in the game.
"""

import os
import pathlib
import shutil
import struct
import subprocess
import sys
import time
import zlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
RUNTIME = ROOT / "internal/launch/runtime"
SESSIONS = ROOT / "build/test/sessions"


def windows(path):
    return "Z:" + str(pathlib.Path(path).resolve()).replace("/", "\\")


def environment(name):
    wine, prefix = os.environ["RESTOMOD_TEST_WINE"], os.environ["RESTOMOD_TEST_PREFIX"]
    return wine, os.environ | {"WINEPREFIX": prefix, "WINEDEBUG": "-all", "RESTOMOD_REMOTE": name}


def start(name, exe, *mods):
    folder = SESSIONS / name
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    shutil.copytree(RUNTIME, folder / "runtime")
    wine, env = environment(name)
    command = [wine, "explorer", f"/desktop={name},1024x768", windows(folder / "runtime/restomod-launch.exe"),
               "--log", windows(folder / "log.txt"), windows(exe)]
    command += [windows(mod) for mod in mods] + [windows(ROOT / "runtime/test/remote")]
    with open(folder / "wine.txt", "wb") as output:
        subprocess.Popen(command, env=env, stdin=subprocess.DEVNULL, stdout=output, stderr=output, start_new_session=True)
    print(lua(name, "return restomod.game.name", 90))


def lua(name, code, seconds=60):
    folder = SESSIONS / name
    number = time.time_ns() // 1000
    (folder / "in.new").write_text(f"-- {number}\n{code}", encoding="utf-8")
    (folder / "in.new").rename(folder / "in.lua")
    answer = folder / f"out.{number}"
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if answer.exists():
            text = answer.read_text(encoding="utf-8", errors="replace")
            answer.unlink()
            return text
        time.sleep(0.05)
    log(name)
    sys.exit(f"no answer after {seconds} seconds, the game does not draw or has ended")


def shot(name, target):
    picture = SESSIONS / name / "shot.bmp"
    picture.unlink(missing_ok=True)
    lua(name, "shot()")
    data = picture.read_bytes()
    width, height = struct.unpack_from("<ii", data, 18)
    height = -height
    pixels = memoryview(data)[54:]
    rows = bytearray()
    for y in range(height):
        row = pixels[y * width * 4:(y + 1) * width * 4]
        colors = bytearray(width * 3)
        colors[0::3], colors[1::3], colors[2::3] = row[2::4], row[1::4], row[0::4]
        rows += b"\0" + colors

    def chunk(kind, content):
        return struct.pack(">I", len(content)) + kind + content + struct.pack(">I", zlib.crc32(kind + content))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    pathlib.Path(target).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
                                     chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b""))
    print(f"{target}: {width}x{height}")


def log(name):
    file = SESSIONS / name / "log.txt"
    print(file.read_text(encoding="utf-8", errors="replace") if file.exists() else "no log")


def stop(name):
    (SESSIONS / name / "in.lua").write_text("-- 0\nstop()", encoding="utf-8")


if __name__ == "__main__":
    actions = {"start": start, "lua": lambda name, code: print(lua(name, code)), "shot": shot, "log": log, "stop": stop}
    if len(sys.argv) < 3 or sys.argv[1] not in actions:
        sys.exit(__doc__)
    actions[sys.argv[1]](*sys.argv[2:])

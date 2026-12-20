"""Offline macOS control experiment. No database or credential inputs."""
from hashlib import sha256
from io import BytesIO
from pathlib import Path
import subprocess
import sys
import tempfile
from zipfile import ZipFile


HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / ".build/interop/sqlite3mc-2.8.0.zip"
DIGEST = "426d5f6c1800f6da21bb2f6b8c1ec8f7cd219b48bc4d54319859e5c345444c0f"


def checked_sources():
    if not SOURCE.is_file() or SOURCE.is_symlink() or SOURCE.stat().st_size != 4_094_587:
        raise SystemExit("缺少指定版本的原始碼壓縮檔，請參閱 che-line-mcp/README.md。")
    contents = SOURCE.read_bytes()
    if sha256(contents).hexdigest() != DIGEST:
        raise SystemExit("SQLite3 Multiple Ciphers 原始碼摘要不符，停止編譯。")
    return contents


def main():
    if len(sys.argv) != 1:
        raise SystemExit("本測試只使用自行產生的測試資料，不接受任何參數。")
    contents = checked_sources()
    with tempfile.TemporaryDirectory(prefix="line-crypto-control-", dir="/private/tmp") as path:
        root = Path(path)
        with ZipFile(BytesIO(contents)) as archive:
            for name in ("sqlite3mc_amalgamation.c", "sqlite3mc_amalgamation.h"):
                (root / name).write_bytes(archive.read(name))
        # Compile the standalone test only. Keep it out of SwiftPM's link graph.
        def xcrun(*args):
            return subprocess.check_output(["/usr/bin/xcrun", *args], text=True, timeout=15).strip()

        clang = xcrun("--find", "clang")
        swiftc = xcrun("--find", "swiftc")
        sdk = xcrun("--sdk", "macosx", "--show-sdk-path")
        env = {"PATH": "/usr/bin:/bin", "HOME": path, "TMPDIR": path, "LC_ALL": "C",
               "SDKROOT": sdk, "CLANG_MODULE_CACHE_PATH": str(root / "modules")}

        def run(*args):
            subprocess.run(args, cwd=path, env=env, stdin=subprocess.DEVNULL, timeout=120, check=True)

        run(clang, "-std=gnu11", "-O1", "-DSQLITE_THREADSAFE=1",
            "-DSQLITE_OMIT_LOAD_EXTENSION=1", "-DSQLITE_TEMP_STORE=3",
            "-c", "sqlite3mc_amalgamation.c", "-o", "mc.o")
        run(clang, "-std=gnu11", "-Wall", "-Wextra", "-Werror", "-O1", "-I.",
            "-c", str(HERE / "roundtrip.c"), "-o", "roundtrip.o")
        reader = HERE.parents[1] / "Sources/LineLocalReader"
        run(swiftc, "-sdk", sdk, "-parse-as-library", "-package-name", "LineFixture",
            "-module-cache-path", str(root / "modules"),
            str(reader / "Snapshot.swift"), str(reader / "Query.swift"),
            str(reader / "ReadOnlyStore.swift"), str(reader / "NativeReader.swift"),
            str(reader / "NativeProbe.swift"), str(reader / "LineAppState.swift"),
            str(reader / "NativeVerification.swift"),
            str(HERE / "FixtureQuery.swift"), "roundtrip.o", "mc.o", "-o", "roundtrip")
        run("/usr/bin/sqlite3", "-version")
        run("./roundtrip")
        if list(root.glob("generated-*")):
            raise SystemExit("合成資料庫未清理。")


if __name__ == "__main__":
    main()

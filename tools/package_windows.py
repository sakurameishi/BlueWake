"""Build a portable Blue Wake Windows x64 zip and verify the extracted game."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

PROJECT = Path(__file__).resolve().parents[1]


def run(exe, cwd, log, *args):
    result = subprocess.run(
        [str(exe), "--headless", "--audio-driver", "Dummy", "--log-file", str(log), *args],
        cwd=cwd, timeout=900, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0)
    )
    report = log.read_text(encoding="utf-8", errors="replace") if log.exists() else ""
    # On isolated Windows systems Godot may fall back to its bundled CA store.
    errors = [line for line in report.splitlines() if "ERROR:" in line
              and "Failed to read the root certificate store" not in line]
    if result.returncode != 0 or not report or errors or "\nFAIL " in report:
        raise RuntimeError(f"Headless verification failed ({result.returncode})\n{report}")
    return report


def write_txt(path, text):
    path.write_bytes(text.strip().replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8-sig")
                     + b"\r\n")


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--godot", type=Path, required=True,
                     help="Path to the Windows x64 Godot editor binary, not the console shim")
    cli.add_argument("--output", type=Path, default=PROJECT / "dist")
    cli.add_argument("--version", default="0.7.0-test.1")
    options = cli.parse_args()
    exe = options.godot.resolve(strict=True)
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){2}(?:-[0-9a-zA-Z.-]+)?", options.version):
        cli.error("Expected a version such as 0.7.0-test.1")
    if exe.stem.endswith("_console") or exe.with_suffix(".pck").exists():
        cli.error("Provide a standalone Godot Windows x64 editor executable without a companion PCK")
    dest = options.output.resolve()
    dest.mkdir(parents=True, exist_ok=True)
    name = f"BlueWake-{options.version}-windows-x64.zip"
    archive = dest / name
    with tempfile.TemporaryDirectory(prefix="bluewake-", dir=dest) as temp:
        work = Path(temp)
        source = work / "build"
        source.mkdir()
        run(exe, PROJECT, work / "build.log", "--path", str(PROJECT),
            "--script", "res://tools/pack.gd", "--", str(source))
        shutil.copyfile(exe, source / "BlueWake.exe")
        docs = PROJECT / "docs"
        start = (docs / "start-here.txt").read_text(encoding="utf-8")
        write_txt(source / "先读我.txt", start.replace("{version}", options.version))
        manual = (docs / "flight-manual.md").read_text(encoding="utf-8").replace("**", "")
        manual = re.sub(r"(?m)^#+ ", "", manual)
        manual = re.sub(r"(?m)^\|[ \-:|]+\|\s*\n", "", manual)
        manual = "\n".join(row.strip("| ") if row.startswith("|") else row
                           for row in manual.splitlines())
        write_txt(source / "飞行手册.txt", manual)
        files = ["BlueWake.exe", "BlueWake.pck", "Godot-LICENSE.txt", "先读我.txt", "飞行手册.txt"]
        with zipfile.ZipFile(work / name, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
            for item in files:
                z.write(source / item, f"BlueWake/{item}")
        clean = work / "解压测试"
        with zipfile.ZipFile(work / name) as z:
            if z.testzip() is not None or set(z.namelist()) != {"BlueWake/" + item for item in files}:
                raise RuntimeError("ZIP integrity check failed")
            z.extractall(clean)
        game = clean / "BlueWake"
        for item in files:
            if digest(source / item) != digest(game / item):
                raise RuntimeError("Extracted file mismatch: " + item)
        print("ZIP integrity and file hashes OK", flush=True)
        app = game / "BlueWake.exe"
        report = run(app, game, work / "boot.log", "--verbose", "--quit-after", "12")
        if "res://main.tscn" not in report:
            raise RuntimeError("Packaged game did not load its main scene")
        print("Boot OK", flush=True)
        for suite, marker in [("regression", "RESULT "), ("mission", "SORTIE PASS"), ("operations", "OPERATIONS "),
                              ("sortie_state", "SORTIE STATE "), ("wing_ai", "WING AI "),
                              ("handling", "HANDLING "), ("rudder", "RUDDER "),
                              ("flight_surfaces", "FLIGHT SURFACES "), ("crash", "CRASH "), ("naval", "NAVAL "),
                              ("audio", "AUDIO "), ("engine", "ENGINE "), ("ambience", "AMBIENCE "),
                              ("surface", "SURFACE "), ("fleet", "FLEET PASS"),
                              ("wires", "WIRES "), ("landing_gear", "LANDING GEAR "),
                              ("optical_impact", "OPTICAL IMPACT "), ("cockpit_optics", "COCKPIT OPTICS "),
                              ("ship_detail", "MODELS "),
                              ("fortifications", "FORTIFICATIONS "), ("land", "LAND "),
                              ("field_aa", "FIELD AA "), ("air_support", "AIR SUPPORT "),
                              ("deck_cycle", "DECK CYCLE "), ("air_battle", "AIR BATTLE "),
                              ("island_sortie", "ISLAND SORTIES 4 / 4")]:
            report = run(app, game, work / f"{suite}.log",
                         "--script", str(PROJECT / "tests" / f"{suite}.gd"))
            if marker not in report:
                raise RuntimeError(report)
            print(next(line for line in report.splitlines() if marker in line), flush=True)
        (work / name).replace(archive)
    checksum = digest(archive)
    dest.joinpath(name + ".sha256").write_bytes(f"{checksum}  {name}\n".encode("ascii"))
    print(archive, archive.stat().st_size, checksum)


if __name__ == "__main__":
    main()

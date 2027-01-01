"""Build a portable Blue Wake Windows x64 zip and verify the extracted game."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
import hashlib
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

PROJECT = Path(__file__).resolve().parents[1]


def run(exe, cwd, log, *args):
    profile = log.parent / (log.stem + "-profile")
    profile.mkdir(exist_ok=True)
    result = subprocess.run(
        [str(exe), "--headless", "--audio-driver", "Dummy", "--log-file", str(log), *args],
        env=dict(os.environ, APPDATA=str(profile), LOCALAPPDATA=str(profile)),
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
    cli.add_argument("--version", default="0.25.0-test.1")
    cli.add_argument("--jobs", type=int, default=1, choices=range(1, 5),
                     help="Concurrent headless test processes (default 1)")
    options = cli.parse_args()
    exe = options.godot.resolve(strict=True)
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){2}(?:-[0-9a-zA-Z.-]+)?", options.version):
        cli.error("Expected a version such as 0.15.0-test.1")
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
        manual = re.sub(r"v\d+\.\d+\.\d+(?:-[0-9a-zA-Z.-]+)?", "v" + options.version, manual, count=1)
        manual = manual.replace("[Linux 部署说明](../server/README.md)", "Linux 服务端压缩包中的 README.md")
        manual = re.sub(r"(?m)^#+ ", "", manual)
        manual = re.sub(r"(?m)^\|[ \-:|]+\|\s*\n", "", manual)
        manual = "\n".join(row.strip("| ") if row.startswith("|") else row
                           for row in manual.splitlines())
        write_txt(source / "飞行手册.txt", manual)
        shutil.copyfile(PROJECT / "battle.ini", source / "battle.ini")
        files = ["battle.ini", "BlueWake.exe", "BlueWake.pck", "Godot-LICENSE.txt", "先读我.txt", "飞行手册.txt"]
        for guide, leaf in [("east-maps.md", "东线地图考据.txt"), ("east-air.md", "东线飞行员手册.txt"),
                            ("east-armor.md", "东线装甲手册.txt")]:
            write_txt(source / leaf, (docs / guide).read_text(encoding="utf-8"))
            files.append(leaf)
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
        suites = [("berlin_layout", "BERLIN LAYOUT "), ("berlin_guns", "BERLIN GUNS "),
                  ("berlin_collapse", "BERLIN COLLAPSE "), ("quality", "QUALITY "),
                  ("field_benchmark", "FIELD BENCHMARK "), ("east_campaign", "EAST CAMPAIGN "), ("east_models", "EAST MODELS "),
                  ("east_armor", "EAST ARMOR "), ("east_front", "EAST FRONT "),
                  ("east_flight", "EAST FLIGHT "), ("east_air_ai", "EAST AIR AI "),
                  ("tank_guns", "TANK GUNS "), ("mounted_fire", "MOUNTED FIRE "),
                  ("m16_feed", "M16 FEED "), ("vehicle_depots", "VEHICLE DEPOTS "),
                  ("scope_fire", "SCOPE FIRE "), ("cover_layout", "COVER LAYOUT "),
                  ("infantry_cover", "INFANTRY COVER "),
                  ("tank_gun_hud", "TANK GUN HUD "), ("sandbox_guns", "SANDBOX GUNS "),
                  ("armor", "ARMOR "), ("ground_armor", "GROUND ARMOR "), ("ground_contact", "GROUND CONTACT "),
                  ("frame_pacing", "FRAME PACING "), ("driver", "DRIVER "),
                  ("regression", "RESULT "), ("hangar", "HANGAR "), ("mission", "SORTIE PASS"), ("operations", "OPERATIONS "),
                              ("sortie_state", "SORTIE STATE "), ("wing_ai", "WING AI "),
                              ("handling", "HANDLING "), ("rudder", "RUDDER "),
                              ("acro", "ACRO "), ("acro_view", "ACRO VIEW "), ("acro_demo", "ACRO DEMO "),
                              ("bindings", "BINDINGS "), ("binding_editor", "BINDING EDITOR "),
                              ("direct_flight", "DIRECT FLIGHT "), ("hint_policy", "HINT POLICY "),
                              ("pointer_roll", "POINTER ROLL "), ("sea_campaign", "SEA CAMPAIGN "),
                              ("flight_surfaces", "FLIGHT SURFACES "), ("crash", "CRASH "), ("naval", "NAVAL "),
                              ("audio", "AUDIO "), ("engine", "ENGINE "), ("ambience", "AMBIENCE "),
                              ("surface", "SURFACE "), ("fleet", "FLEET PASS"),
                              ("wires", "WIRES "), ("landing_gear", "LANDING GEAR "),
                              ("optical_impact", "OPTICAL IMPACT "), ("cockpit_optics", "COCKPIT OPTICS "),
                              ("weapon_migration", "WEAPON MIGRATION "), ("weapon_input", "WEAPON INPUT "),
                              ("manual_launch", "MANUAL LAUNCH "), ("landing_assist", "LANDING ASSIST "),
                              ("aircraft_models", "AIRCRAFT MODELS "), ("aircraft_physics", "AIRCRAFT PHYSICS "),
                              ("aircraft_selection", "AIRCRAFT SELECTION "), ("net_approach", "NET APPROACH "), ("ship_detail", "MODELS "),
                              ("fortifications", "FORTIFICATIONS "), ("land", "LAND "),
                              ("theatre_layout", "THEATRE LAYOUT "), ("island_scale", "ISLAND SCALE "), ("island_airfield", "ISLAND AIRFIELD "),
                              ("island_aa", "ISLAND AA "), ("aa_tracers", "AA TRACERS "), ("field_aa", "FIELD AA "), ("air_support", "AIR SUPPORT "),
                              ("deck_cycle", "DECK CYCLE "), ("air_battle", "AIR BATTLE "),
                              ("island_sortie", "ISLAND SORTIES 4 / 4"),
                              ("runway", "RUNWAY "), ("net_combat", "NET COMBAT "),
                              ("sandbox_editor", "SANDBOX EDITOR "), ("sandbox_ground", "SANDBOX GROUND "),
                              ("sandbox_contact", "SANDBOX CONTACT "), ("contact_ui", "CONTACT UI "),
                              ("sandbox_match", "SANDBOX MATCH "),
                              ("sandbox_motors", "SANDBOX MOTORS "), ("sandbox_seats", "SANDBOX SEATS "),
                              ("vehicle_instruments", "VEHICLE INSTRUMENTS "), ("battle_rules", "BATTLE RULES "),
                              ("net_match", "NET MATCH "), ("net_fragments", "NET FRAGMENTS ")]

        def verify_suite(suite, marker, *case):
            label = "_".join((suite, *case))
            extra = ("--", *case) if case else ()
            report = run(app, game, work / f"{label}.log",
                         "--script", str(PROJECT / "tests" / f"{suite}.gd"), *extra)
            if marker not in report:
                raise RuntimeError(report)
            print((" ".join(case) + " " if case else "") +
                  next(line for line in report.splitlines() if marker in line), flush=True)

        # Queue full-length sorties first. Workers have isolated user data,
        # and every suite reads the same unmodified extracted binary and pack.
        heavy = ["island_sortie", "operations", "fleet", "mission", "deck_cycle"]
        suites.sort(key=lambda s: heavy.index(s[0]) if s[0] in heavy else len(heavy))
        with ThreadPoolExecutor(max_workers=options.jobs) as pool:
            results = []
            for suite, marker in suites:
                if suite == "island_sortie":
                    for island in ("iwo", "okinawa"):
                        for side in ("us", "jp"):
                            results.append(pool.submit(verify_suite, suite, "ISLAND SORTIES 1 / 1", island, side))
                else:
                    results.append(pool.submit(verify_suite, suite, marker))
            for result in as_completed(results):
                result.result()
        (work / name).replace(archive)
    checksum = digest(archive)
    dest.joinpath(name + ".sha256").write_bytes(f"{checksum}  {name}\n".encode("ascii"))
    print(archive, archive.stat().st_size, checksum)


if __name__ == "__main__":
    main()

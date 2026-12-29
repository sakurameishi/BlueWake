"""Use an independent headless game server bound only to localhost."""
import argparse
import os
from pathlib import Path
import secrets
import socket
import subprocess as sp
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
FLAGS = getattr(sp, "CREATE_NO_WINDOW", 0)

def run(godot, client=None, server=None, script='net_loop'):
    with tempfile.TemporaryDirectory(prefix="bluewake-net-") as directory:
        base = Path(directory)
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.bind(("127.0.0.1", 0))
            port = sock.getsockname()[1]
        env = dict(os.environ, BLUEWAKE_PASSWORD=secrets.token_urlsafe(16),
                   BLUEWAKE_BIND='127.0.0.1', BLUEWAKE_PORT=str(port),
                   APPDATA=directory, LOCALAPPDATA=directory)
        args = ["--headless", "--audio-driver", "Dummy", "--log-file"]
        out = base / "server.log"
        src = server or ROOT
        path = [str(godot), *args, str(out), "--path", str(src), "--script", "res://dedicated.gd"]
        proc = sp.Popen(path, cwd=src, env=env, creationflags=FLAGS, stdout=sp.DEVNULL, stderr=sp.STDOUT)
        def read(p):
            return p.read_text(encoding="utf-8", errors="replace") if p.exists() else ""
        try:
            for _ in range(250):
                if "BLUE WAKE READY" in read(out): break
                if proc.poll() is not None or "SCRIPT ERROR" in read(out): break
                time.sleep(0.1)
            if "BLUE WAKE READY" not in read(out):
                raise RuntimeError("Server startup failed")
            log = base / "client.log"
            app = client or godot
            command = [str(app), *args, str(log)]
            if not client: command += ["--path", str(ROOT)]
            command += ["--script", str(ROOT / "tests" / (script+".gd")), "--quit-after", "6500" if script=="net_controls" else "3600"]
            test = sp.run(command, cwd=app.parent if client else ROOT, env=env, creationflags=FLAGS,
                          timeout=125 if script=="net_controls" else 90, stdout=sp.DEVNULL, stderr=sp.STDOUT)
            report = read(log)
            print(report[:1600])
            if (test.returncode or script.replace('_',' ').upper()+' ' not in report or
                'SCRIPT ERROR' in report or 'SCRIPT ERROR' in read(out) or '\nFAIL ' in report):
                raise RuntimeError("Loopback failed")
        finally:
            if proc.poll() is None: proc.terminate()
            proc.wait(timeout=10)
            print(read(out)[:1250])

if __name__ == "__main__":
    cli = argparse.ArgumentParser()
    cli.add_argument("--godot", type=Path, required=True)
    cli.add_argument("--server", type=Path)
    cli.add_argument("--client", type=Path)
    cli.add_argument("--script", default="net_loop")
    opt = cli.parse_args()
    run(opt.godot.resolve(),opt.client.resolve() if opt.client else None,
        opt.server.resolve() if opt.server else None,opt.script)

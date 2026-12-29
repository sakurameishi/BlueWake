"""Build the portable Linux/amd64 server. All packaging uses Python's stdlib.

Prepare an empty cache folder with the two official files named below, or
pass --download to retrieve and verify them. --license must name the Godot
license notice from the matching Windows distribution. Example:

python tools/package_server.py --cache ./dist/cache --output ./dist \
  --license ./dist/Godot-LICENSE.txt --download
"""
import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path
import re
import struct
import tarfile
import tempfile
import urllib.request
import zipfile

PROJECT = Path(__file__).resolve().parents[1]
META = PROJECT / "server"
VERSION = "0.8.0-test.1"
TAG = f"bluewake-server:{VERSION}"
ARCHIVE = f"BlueWake-{VERSION}-linux-amd64.zip"
APP = ("dedicated.gd", "net_match.gd", "net_protocol.gd", "net_combat.gd", "flight.gd")
ENGINE = "Godot_v4.7.2-stable_linux.x86_64"
FILES = {
    "godot.zip": (
        "https://downloads.godotengine.org/?flavor=stable&platform=linux.64&slug=linux.x86_64.zip&version=4.7.2",
        "cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4",
    ),
    "base.tar.gz": (
        "https://raw.githubusercontent.com/debuerreotype/docker-debian-artifacts/"
        "487d9833dca11a746bb161bf9c7d7277a17c41b3/bookworm/slim/oci/blobs/rootfs.tar.gz",
        "4f533ded413922a274cb1da49863b31e97ccade8007d1238b7644a7534bc3200",
    ),
}
BLOB = "blobs/sha256/"
MEDIA = "application/vnd.oci.image."
ENTRY = ["/opt/bluewake/godot", "--headless", "--audio-driver", "Dummy",
         "--path", "/opt/bluewake", "--script", "res://dedicated.gd"]


def check(ok, reason):
    if not ok:
        raise ValueError(reason)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def compact(doc):
    return json.dumps(doc, separators=(",", ":"), sort_keys=True).encode()


def dependency(options, name):
    url, digest = FILES[name]
    dest = options.cache / name
    if not dest.is_file() and options.download:
        with urllib.request.urlopen(url, timeout=180) as response:
            data = response.read()
        check(sha(data) == digest, f"Download digest mismatch for {name}")
        options.cache.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
    data = dest.read_bytes()
    check(sha(data) == digest, f"Cache digest mismatch for {name}")
    return data


def needed(data):
    # Read the interpreter and DT_NEEDED from the static ELF headers. The
    # package can be built on a non-Linux host without executing foreign code.
    header = struct.unpack_from("<16sHHIQQQIHHHHHH", data)
    check(header[0][:6] == b"\x7fELF\x02\x01" and header[2] == 62, "Expected ELF64 x86_64")
    segments = []
    interp = None
    for i in range(header[10]):
        pt, _, off, address, _, size, _, _ = struct.unpack_from(
            "<IIQQQQQQ", data, header[5] + i * header[9])
        if pt == 1:  # PT_LOAD
            segments.append((address, off, size))
        elif pt == 2:  # PT_DYNAMIC
            dynamic = [struct.unpack_from("<qQ", data, j) for j in range(off, off + size, 16)]
        elif pt == 3:  # PT_INTERP
            interp = data[off:off + size].rstrip(b"\0").decode()
    table = dict(dynamic)[5]
    start = next(o + table - v for v, o, n in segments if v <= table < v + n)
    return interp, {data[start + i:data.index(0, start + i)].decode()
                    for tag, i in dynamic if tag == 1}


def audit_binary(engine, base):
    interpreter, libraries = needed(engine)
    check(interpreter == "/lib64/ld-linux-x86-64.so.2", "Unexpected ELF interpreter")
    with tarfile.open(fileobj=io.BytesIO(base)) as root:
        names = {p.name.removeprefix("./"): p for p in root}
        check(names["lib64"].linkname == "usr/lib64" and
              names["usr" + interpreter].issym(), "Missing interpreter symlink")
        versions = set()
        for lib in libraries:
            name = "usr/lib/x86_64-linux-gnu/" + lib
            check(name in names and names[name].isfile(), f"Missing library {lib}")
            versions.update(re.findall(rb"GLIBC_[0-9.]+", root.extractfile(names[name]).read()))
        check(set(re.findall(rb"GLIBC_[0-9.]+", engine)) <= versions, "Incompatible GLIBC")
        check("usr/bin/grep" in names and "usr/bin/dash" in names, "Missing health check tools")
        status = root.extractfile(names["var/lib/dpkg/status"]).read().decode()
    print("ELF amd64 dependency check:", ", ".join(sorted(libraries)), flush=True)
    records = []
    for package in status.split("\n\n"):
        fields = dict(re.findall(r"^(Package|Version|Source): (.+)$", package, re.M))
        if "Package" in fields:
            records.append("\t".join((fields["Package"], fields["Version"],
                                      fields.get("Source", fields["Package"]))))
    return ("Package\tVersion\tSource\n" + "\n".join(sorted(records)) + "\n").encode()


def put(tar, name, data, mode=0o644):
    header = tarfile.TarInfo(name)
    header.size = len(data)
    header.mode = mode
    tar.addfile(header, io.BytesIO(data))


def server_files(notice):
    files = {name: (PROJECT / name).read_bytes() for name in APP}
    files.update({"project.godot": (META / "project.godot").read_bytes(),
                  "Godot-LICENSE.txt": notice})
    for name in APP:
        for dep in re.findall(r'["\']res://([^"\']+)["\']', files[name].decode()):
            check(dep in files, f"Undeclared server dependency {name} -> {dep}")
    return files


def make_image(dest, engine, base, files):
    extra = io.BytesIO()
    with tarfile.open(fileobj=extra, mode="w") as layer:
        for folder in ("opt", "opt/bluewake"):
            info = tarfile.TarInfo(folder + "/")
            info.type, info.mode = tarfile.DIRTYPE, 0o755
            layer.addfile(info)
        put(layer, "opt/bluewake/godot", engine, 0o755)
        for name, data in files.items():
            put(layer, "opt/bluewake/" + name, data)
    # Store uncompressed layers once, referred to by both the OCI index and
    # the classic Docker save manifest. The outer zip compresses them together.
    with tarfile.open(dest, "w") as tar:
        def blob(mime, data):
            digest = sha(data)
            put(tar, BLOB + digest, data)
            return {"mediaType": MEDIA + mime, "digest": "sha256:" + digest,
                    "size": len(data)}

        layers = [blob("layer.v1.tar", d) for d in (base, extra.getvalue())]
        config = blob("config.v1+json", compact({
            "architecture": "amd64", "os": "linux",
            "rootfs": {"type": "layers", "diff_ids": [v["digest"] for v in layers]},
            "history": [{"created_by": "debian:bookworm-slim 20261218"},
                        {"created_by": "Blue Wake dedicated server " + VERSION}],
            "config": {
                "User": "65534:65534", "WorkingDir": "/opt/bluewake",
                "Entrypoint": ENTRY, "ExposedPorts": {"27888/udp": {}},
                "Env": ["PATH=/usr/bin:/bin", "HOME=/tmp", "BLUEWAKE_PORT=27888"],
                "Labels": {"org.opencontainers.image.title": "Blue Wake Dedicated",
                           "org.opencontainers.image.version": VERSION}
            }
        }))
        manifest = blob("manifest.v1+json", compact({
            "schemaVersion": 2, "mediaType": MEDIA + "manifest.v1+json",
            "config": config, "layers": layers,
        }))
        manifest["annotations"] = {"io.containerd.image.name": "docker.io/library/" + TAG,
                                   "org.opencontainers.image.ref.name": TAG}
        manifest["platform"] = {"os": "linux", "architecture": "amd64"}
        put(tar, "index.json", compact({"schemaVersion": 2, "mediaType": MEDIA + "index.v1+json",
                                        "manifests": [manifest]}))
        put(tar, "oci-layout", compact({"imageLayoutVersion": "1.0.0"}))
        put(tar, "manifest.json", compact([{
            "Config": BLOB + config["digest"][7:], "RepoTags": [TAG],
            "Layers": [BLOB + v["digest"][7:] for v in layers],
        }]))


def verify_image(path, files, engine):
    with tarfile.open(path) as image:
        def read(name):
            return image.extractfile(name).read()

        def resolve(desc):
            data = read(BLOB + desc["digest"][7:])
            check(len(data) == desc["size"] and desc["digest"] == "sha256:" + sha(data),
                  "Image blob digest mismatch")
            return data

        docker = json.loads(read("manifest.json"))[0]
        manifest = json.loads(resolve(json.loads(read("index.json"))["manifests"][0]))
        config = json.loads(resolve(manifest["config"]))
        check(config["config"]["Entrypoint"] == ENTRY and docker["RepoTags"] == [TAG] and
              docker["Config"] == BLOB + manifest["config"]["digest"][7:], "Image metadata")
        for i, descriptor in enumerate(manifest["layers"]):
            raw = resolve(descriptor)
            check(descriptor["digest"] == config["rootfs"]["diff_ids"][i] and
                  docker["Layers"][i] == BLOB + descriptor["digest"][7:], "Image layer order")
        with tarfile.open(fileobj=io.BytesIO(raw)) as app:
            check(app.getmember("opt/bluewake/godot").mode == 0o755, "Engine permissions")
            for name, expected in {**files, "godot": engine}.items():
                check(app.extractfile("opt/bluewake/" + name).read() == expected, name)
    print("OCI + Docker manifests, Linux engine and all server files verified", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--license", type=Path, required=True)
    parser.add_argument("--download", action="store_true")
    options = parser.parse_args()
    base = gzip.decompress(dependency(options, "base.tar.gz"))
    with zipfile.ZipFile(io.BytesIO(dependency(options, "godot.zip"))) as z:
        engine = z.read(ENGINE)
    packages = audit_binary(engine, base)
    notice = options.license.read_bytes()
    check(notice.startswith(b"Godot Engine 4.7.2") and len(notice) > 40000, "Godot license mismatch")
    files = server_files(notice)
    compose = (META / "docker-compose.yml").read_bytes()
    check(TAG.encode() in compose and b"27888:27888/udp" in compose, "Unexpected Compose target")
    options.output.mkdir(parents=True, exist_ok=True)
    dest = options.output / ARCHIVE
    with tempfile.TemporaryDirectory(dir=options.output) as work:
        image = Path(work) / "bluewake-server.tar"
        make_image(image, engine, base, files)
        verify_image(image, files, engine)
        outer = Path(work) / ARCHIVE
        with zipfile.ZipFile(outer, "w", zipfile.ZIP_DEFLATED, compresslevel=5) as z:
            folder = "BlueWake-server/"
            z.write(image, folder + image.name)
            z.writestr(folder + "image.sha256", f"{sha(image.read_bytes())}  {image.name}\n")
            z.writestr(folder + "Godot-LICENSE.txt", notice)
            z.writestr(folder + "Debian-packages.txt", packages)
            for name in ("docker-compose.yml", "README.md", "start.sh"):
                data = (META / name).read_bytes().replace(b"\r\n", b"\n")
                item = zipfile.ZipInfo(folder + name)
                item.create_system = 3  # Store Unix permissions even when packing on Windows.
                item.external_attr = (0o100755 if name == "start.sh" else 0o100644) << 16
                z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(outer) as z:
            check(z.testzip() is None and len(z.namelist()) == 7, "Archive integrity")
            check(z.getinfo(folder + "start.sh").external_attr >> 16 == 0o100755, "Script permissions")
        outer.replace(dest)
    digest = sha(dest.read_bytes())
    dest.with_suffix(".zip.sha256").write_bytes(f"{digest}  {ARCHIVE}\n".encode())
    print(dest, dest.stat().st_size, digest)


if __name__ == "__main__":
    main()

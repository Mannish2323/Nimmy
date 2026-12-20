"""Pin and unpack only the runtime files. No downloads take place in the app."""
import hashlib
import os
from pathlib import Path
import sys
import tarfile
import urllib.request
import zipfile

cache = Path(os.environ.get("NIMMY_ASSET_CACHE", Path.home() / ".cache" / "nimmy"))
cache.mkdir(parents=True, exist_ok=True)
target = Path(sys.argv[1])


def fetch(name, url, expected):
    path = cache / name
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
        data = urllib.request.urlopen(url, timeout=120).read()
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError(f"Invalid checksum for {name}")
        path.write_bytes(data)
    return path


def save(path, data):
    destination = target / path
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(data)


three = fetch("three.tgz", "https://registry.npmjs.org/three/-/three-0.186.0.tgz",
              "61eeff9d7616005c9a481c796f52287d81fbbbc0d55eaca5565322924252c1aa")
with tarfile.open(three) as bundle:
    for name in ("build/three.core.js", "build/three.module.js", "LICENSE"):
        save("jelly/" + Path(name).name, bundle.extractfile("package/" + name).read())

for variant, digest in (
    ("en-in-0.4", "20663dcac4d5cb783a579c54d98339344a688e4ec6e1b4a4b059fd1235454cc7"),
    ("hi-0.22", "7c50a10866889f0ac21d912c20537a055a597ed09fc1d3e5bcd798f9f0017e48"),
):
    model = "vosk-model-small-" + variant
    archive = fetch(model + ".zip", "https://alphacephei.com/vosk/models/" + model + ".zip", digest)
    with zipfile.ZipFile(archive) as bundle:
        manifest = {}
        for member in bundle.infolist():
            if member.is_dir():
                continue
            relative = Path(member.filename).relative_to(model)
            if ".." in relative.parts:
                raise ValueError("Invalid asset path")
            content = bundle.read(member)
            save(Path("speech") / variant / relative, content)
            manifest[relative.as_posix()] = hashlib.sha256(content).hexdigest()
        save("speech/" + variant + ".sha256",
             "".join(f"{h} {n}\n" for n, h in sorted(manifest.items())).encode())

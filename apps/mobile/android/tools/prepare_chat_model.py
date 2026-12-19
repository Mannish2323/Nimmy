"""Package a checksum-pinned, unmodified LiteRT-LM model for offline chat."""
import hashlib
import os
from pathlib import Path
import shutil
import sys
import tempfile
from urllib.request import urlopen

REVISION = "e6bb3e4a1eb3f663153f0c1c12b735d64be657a7"
SHA256 = "03e7da1eb1108b50dffaa9bb52cc7bcbad2eb0c66ca990267f480c1e545d2856"
SIZE = 344671744
URL = (f"https://huggingface.co/litert-community/Qwen3-0.6B/resolve/{REVISION}/"
       "Qwen3-0.6B_dynamic_wi4b32_afp32.litertlm")


def valid(path: Path) -> bool:
    if not path.is_file() or path.stat().st_size != SIZE:
        return False
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest() == SHA256


def prepare(directory: Path) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    dest = directory / "nimmy.litertlm"
    if not valid(dest):
        local = os.environ.get("NIMMY_LOCAL_MODEL_FILE")
        # Keep incomplete downloads out of the asset tree and never accept a
        # substituted model, including when using a local build cache.
        with tempfile.TemporaryDirectory(dir=directory.parent) as tmp:
            temp = Path(tmp) / dest.name
            with (open(local, "rb") if local else urlopen(URL, timeout=180)) as source:
                with temp.open("wb") as output:
                    shutil.copyfileobj(source, output, length=1024 * 1024)
            if not valid(temp):
                raise ValueError("Invalid Nimmy model size or SHA-256")
            temp.replace(dest)
    (directory / "nimmy.sha256").write_text(SHA256, encoding="ascii")


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))

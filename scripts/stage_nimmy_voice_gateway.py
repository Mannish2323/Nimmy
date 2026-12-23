#!/usr/bin/env python3
"""Build a deterministic flat Vercel source bundle; do not deploy."""
from __future__ import annotations
import argparse, hashlib, json
from pathlib import Path
import tempfile, shutil

FILES = {
    "app.py": "services/nimmy-voice-gateway/app.py",
    "requirements.txt": "services/nimmy-voice-gateway/requirements.txt",
    ".python-version": "services/nimmy-voice-gateway/.python-version",
    "livekit_tokens.py": "services/ai-brain/app/services/livekit_tokens.py",
}

def stage(repo: Path, out: Path, project_root: str):
    if project_root not in ("","."):
        raise ValueError("Flat source requires empty Vercel Root Directory.")
    repo = repo.resolve(strict=True)
    out = out.absolute()
    if out.exists() or out.is_symlink():
        raise ValueError("Choose a new output path.")
    out = out.parent.resolve(strict=True) / out.name
    if out == repo or repo in out.parents:
        raise ValueError("Output must be outside source checkout.")
    files = {}
    for name, relative in FILES.items():
        source = repo / relative
        if source.resolve() != source or not source.is_file():
            raise ValueError(f"Missing or symlinked source: {relative}")
        data = source.read_bytes()
        if not data.strip():
            raise ValueError(f"Empty source: {relative}")
        if name.endswith(".py"): compile(data,name,"exec")
        files[name] = data
    if files[".python-version"].strip() != b"3.12":
        raise ValueError("Expected Python 3.12.")
    tmp = Path(tempfile.mkdtemp(prefix=".nimmy-voice-",dir=out.parent))
    try:
        for name,data in files.items(): (tmp/name).write_bytes(data)
        if out.exists() or out.is_symlink(): raise ValueError("Output exists.")
        tmp.rename(out)
    finally:
        if tmp.exists(): shutil.rmtree(tmp)
    return {"deployed":False,"files":{name:hashlib.sha256(data).hexdigest() for name,data in files.items()}}

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo",required=True,type=Path)
    parser.add_argument("--output",required=True,type=Path)
    parser.add_argument("--project-root",required=True)
    args=parser.parse_args()
    print(json.dumps(stage(args.repo,args.output,args.project_root),indent=2))

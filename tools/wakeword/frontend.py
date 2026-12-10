"""Frozen openWakeWord feature contract used by Nimmy's Android runtime.

Uses the application's existing Apache-2.0 ONNX assets. PCM values are signed
16-bit amplitudes, not floats normalized to [-1, 1]. The transform and window
geometry follow dscripka/openWakeWord/openwakeword/utils.py (Apache-2.0).
"""
from __future__ import annotations

import hashlib
import os
from pathlib import Path

# Official ONNX Runtime privacy control must precede the native import.
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
import numpy as np
import onnxruntime as ort

ort.disable_telemetry_events()

ASSET_HASHES = {
    "melspectrogram.onnx": "ba2b0e0f8b7b875369a2c89cb13360ff53bac436f2895cced9f479fa65eb176f",
    "embedding_model.onnx": "70d164290c1d095d1d4ee149bc5e00543250a7316b59f31d056cff7bd3075c1f",
}


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def session(path: Path, threads: int = 1) -> ort.InferenceSession:
    options = ort.SessionOptions()
    options.intra_op_num_threads = threads
    options.inter_op_num_threads = 1
    return ort.InferenceSession(str(path), sess_options=options,
                               providers=["CPUExecutionProvider"])


class Frontend:
    def __init__(self, assets: Path, threads: int = 1):
        for name, expected in ASSET_HASHES.items():
            if sha256(assets / name) != expected:
                raise ValueError(f"Unrecognized frozen frontend asset: {name}")
        self.mel_model = session(assets / "melspectrogram.onnx", threads)
        self.embedding_model = session(assets / "embedding_model.onnx", threads)
        self.reset()

    def mel(self, pcm: np.ndarray) -> np.ndarray:
        if pcm.dtype != np.int16 or pcm.ndim != 1:
            raise ValueError("Expected mono signed PCM16")
        raw = self.mel_model.run(None, {"input": pcm.astype(np.float32)[None]})[0]
        return (raw.reshape(-1, 32) / np.float32(10) + np.float32(2)).astype(np.float32)

    def embed_mels(self, windows: np.ndarray) -> np.ndarray:
        windows = np.asarray(windows, dtype=np.float32).reshape(-1, 76, 32, 1)
        return self.embedding_model.run(None, {"input_1": windows})[0].reshape(-1, 96)

    def clip(self, pcm: np.ndarray) -> np.ndarray:
        mel = self.mel(pcm)
        windows = np.array([mel[start:start + 76]
                            for start in range(0, len(mel) - 75, 8)], dtype=np.float32)
        if not len(windows):
            raise ValueError("Clip is too short for the speech embedding frontend")
        return self.embed_mels(windows)

    def reset(self) -> None:
        self.raw = np.empty(0, dtype=np.int16)
        self.mels = np.ones((76, 32), dtype=np.float32)
        self.embeddings = np.zeros((16, 96), dtype=np.float32)
        self.frames = 0

    def frame(self, pcm: np.ndarray) -> tuple[np.ndarray, bool]:
        """One 80ms frame; ready after 25 updates / two seconds of real audio."""
        if pcm.shape != (1280,) or pcm.dtype != np.int16:
            raise ValueError("Expected exactly 1280 mono PCM16 samples")
        self.raw = np.concatenate((self.raw, pcm))[-1760:]
        self.mels = np.concatenate((self.mels, self.mel(self.raw)))[-76:]
        embedding = self.embed_mels(self.mels[None])[0]
        self.embeddings = np.concatenate((self.embeddings[1:], embedding[None]))
        self.frames += 1
        return self.embeddings.copy(), self.frames >= 25

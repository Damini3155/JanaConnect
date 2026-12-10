"""Pothole inference API for the JanaConnect app.

Run:
    cd ml/pothole
    ../.venv/Scripts/python -m uvicorn api.server:app --host 0.0.0.0 --port 8000

Endpoints:
    GET  /health
    POST /v1/pothole/detect   multipart field "image" (jpg/png)

The app calls this from its AI pipeline (lib/features/ai/services/
pothole_detection_service.dart). If the API is unreachable, the app keeps
its existing classification workflow.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

from fastapi import FastAPI, File, HTTPException, UploadFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from pothole.detector import PotholeDetector  # noqa: E402

MAX_BYTES = 15 * 1024 * 1024

app = FastAPI(title="JanaConnect Pothole Detection API", version="1.0")
_detector: PotholeDetector | None = None


def detector() -> PotholeDetector:
    global _detector
    if _detector is None:
        _detector = PotholeDetector()
    return _detector


@app.on_event("startup")
def _warm_up() -> None:
    if os.environ.get("POTHOLE_SKIP_WARMUP") != "1":
        import numpy as np

        detector().predict(np.zeros((640, 640, 3), dtype=np.uint8))


@app.get("/health")
def health() -> dict:
    d = detector()
    return {"status": "ok", "model_version": d.version, "confidence_threshold": d.conf,
            "auto_accept_confidence": d.auto_accept}


@app.post("/v1/pothole/detect")
async def detect(image: UploadFile = File(...)) -> dict:
    data = await image.read()
    if not data:
        raise HTTPException(400, "Empty image")
    if len(data) > MAX_BYTES:
        raise HTTPException(413, "Image larger than 15 MB")
    try:
        img = PotholeDetector.load_image(data)
    except Exception:
        raise HTTPException(415, "Unsupported or corrupt image")
    return detector().predict(img).to_dict()

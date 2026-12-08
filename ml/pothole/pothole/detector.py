"""Pothole detector: YOLO (trained on RDD2022 D40) + severity estimation."""
from __future__ import annotations

import io
import json
import os
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageOps

from . import severity as sev

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_WEIGHTS = ROOT / "weights" / "best.pt"


@dataclass
class Detection:
    confidence: float
    bounding_box: list[int]  # [x1, y1, x2, y2] in pixels of the EXIF-corrected image
    severity: str
    severity_confidence: float
    severity_score: float
    severity_features: dict


@dataclass
class DetectionResult:
    detected: bool
    category: str | None  # "POTHOLE" or None
    total_potholes: int
    detections: list[Detection]
    overall_severity: str | None
    max_confidence: float
    image_width: int
    image_height: int
    model_version: str
    severity_method: str = sev.METHOD
    confidence_threshold: float = 0.0
    inference_ms: int = 0
    notes: list[str] = field(default_factory=list)

    def to_dict(self) -> dict:
        return asdict(self)


class PotholeDetector:
    def __init__(self, weights: str | os.PathLike | None = None, conf: float | None = None,
                 iou: float = 0.5, imgsz: int = 640, device: str | None = None):
        from ultralytics import YOLO  # imported lazily so severity can be used alone

        self.weights = Path(weights or os.environ.get("POTHOLE_WEIGHTS", DEFAULT_WEIGHTS))
        if not self.weights.exists():
            raise FileNotFoundError(f"Model weights not found: {self.weights}")
        self.model = YOLO(str(self.weights))
        meta_path = self.weights.with_name("model_card.json")
        meta = json.loads(meta_path.read_text()) if meta_path.exists() else {}
        self.version = meta.get("model_version", self.weights.stem)
        # Operating threshold chosen on the validation split (see evaluate.py).
        self.conf = conf if conf is not None else float(
            os.environ.get("POTHOLE_CONF", meta.get("recommended_confidence", 0.35)))
        self.iou = iou
        self.imgsz = imgsz
        self.device = device

    @staticmethod
    def load_image(data: bytes) -> np.ndarray:
        """Decode bytes, apply EXIF rotation (phone photos), return BGR."""
        img = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
        return cv2.cvtColor(np.asarray(img), cv2.COLOR_RGB2BGR)

    def predict_bytes(self, data: bytes) -> DetectionResult:
        return self.predict(self.load_image(data))

    def predict(self, image_bgr: np.ndarray) -> DetectionResult:
        t0 = time.perf_counter()
        h, w = image_bgr.shape[:2]
        res = self.model.predict(image_bgr, conf=self.conf, iou=self.iou, imgsz=self.imgsz,
                                 device=self.device, verbose=False)[0]
        dets: list[Detection] = []
        for box, conf in zip(res.boxes.xyxy.cpu().numpy(), res.boxes.conf.cpu().numpy()):
            s = sev.estimate(image_bgr, tuple(box), float(conf))
            dets.append(Detection(
                confidence=round(float(conf), 3),
                bounding_box=[int(round(v)) for v in box],
                severity=s.severity,
                severity_confidence=s.confidence,
                severity_score=s.score,
                severity_features=s.features,
            ))
        dets.sort(key=lambda d: d.confidence, reverse=True)

        notes = []
        gray = cv2.cvtColor(image_bgr, cv2.COLOR_BGR2GRAY)
        if gray.mean() < 50:
            notes.append("low_light")
        if cv2.Laplacian(gray, cv2.CV_64F).var() < 60:
            notes.append("blurry")

        return DetectionResult(
            detected=bool(dets),
            category="POTHOLE" if dets else None,
            total_potholes=len(dets),
            detections=dets,
            overall_severity=sev.overall([d.severity for d in dets]),
            max_confidence=dets[0].confidence if dets else 0.0,
            image_width=w,
            image_height=h,
            model_version=self.version,
            confidence_threshold=self.conf,
            inference_ms=int((time.perf_counter() - t0) * 1000),
            notes=notes,
        )

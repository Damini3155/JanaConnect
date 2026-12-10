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

# RDD2022 photos are taken from vehicles, so potholes in them are small. A
# citizen's close-up phone photo, where the pothole fills the frame, is outside
# that range: the model then boxes only fragments, at low confidence. The
# image is therefore also run "zoomed out" (shrunk to `scale` of the frame
# and centred on a grey canvas) so a close-up pothole appears at a size the
# model was trained on. Results from all scales are merged.
DEFAULT_SCALES = (1.0, 0.4)
PAD_VALUE = 114  # same grey as YOLO letterboxing


def _zoom_out(image_bgr: np.ndarray, scale: float, imgsz: int):
    """Shrink the image to `scale` of an imgsz canvas. Returns canvas, factor, offset."""
    h, w = image_bgr.shape[:2]
    r = imgsz * scale / max(h, w)
    small = cv2.resize(image_bgr, (max(1, round(w * r)), max(1, round(h * r))), interpolation=cv2.INTER_AREA)
    ch, cw = max(1, round(h * r / scale)), max(1, round(w * r / scale))
    canvas = np.full((ch, cw, 3), PAD_VALUE, np.uint8)
    oy, ox = (ch - small.shape[0]) // 2, (cw - small.shape[1]) // 2
    canvas[oy:oy + small.shape[0], ox:ox + small.shape[1]] = small
    return canvas, r, (ox, oy)


def _merge(boxes: np.ndarray, confs: np.ndarray, iou_thr: float, contain_thr: float = 0.7):
    """Greedy merge across scales: drop a box that overlaps (IoU) or mostly
    lies inside / around a more confident box, so one pothole counts once."""
    order = np.argsort(-confs)
    keep: list[int] = []
    for i in order:
        b = boxes[i]
        area_b = max(1e-6, (b[2] - b[0]) * (b[3] - b[1]))
        dup = False
        for k in keep:
            a = boxes[k]
            iw = max(0.0, min(a[2], b[2]) - max(a[0], b[0]))
            ih = max(0.0, min(a[3], b[3]) - max(a[1], b[1]))
            inter = iw * ih
            area_a = max(1e-6, (a[2] - a[0]) * (a[3] - a[1]))
            if inter / (area_a + area_b - inter) > iou_thr or inter / min(area_a, area_b) > contain_thr:
                dup = True
                break
        if not dup:
            keep.append(int(i))
    return boxes[keep], confs[keep]


def detect_boxes(model, image_bgr: np.ndarray, conf: float, iou: float = 0.5, imgsz: int = 640,
                 scales=DEFAULT_SCALES, device=None):
    """Multi-scale YOLO inference. Returns (boxes Nx4 xyxy in image pixels, confs N),
    sorted by confidence. Shared by the API and scripts/evaluate.py."""
    h, w = image_bgr.shape[:2]
    all_b, all_c = [], []
    for s in scales:
        if s >= 1.0:
            img, r, (ox, oy) = image_bgr, 1.0, (0, 0)
        else:
            img, r, (ox, oy) = _zoom_out(image_bgr, s, imgsz)
        res = model.predict(img, conf=conf, iou=iou, imgsz=imgsz, device=device, verbose=False)[0]
        if len(res.boxes):
            b = res.boxes.xyxy.cpu().numpy().astype(np.float64)
            b[:, [0, 2]] = (b[:, [0, 2]] - ox) / r
            b[:, [1, 3]] = (b[:, [1, 3]] - oy) / r
            b[:, [0, 2]] = b[:, [0, 2]].clip(0, w)
            b[:, [1, 3]] = b[:, [1, 3]].clip(0, h)
            all_b.append(b)
            all_c.append(res.boxes.conf.cpu().numpy().astype(np.float64))
    if not all_b:
        return np.zeros((0, 4)), np.zeros((0,))
    return _merge(np.concatenate(all_b), np.concatenate(all_c), iou)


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
    # Above this the app may register a pothole automatically; detections
    # between confidence_threshold and this are "possible" and go to review.
    auto_accept_confidence: float = 0.5
    auto_accept: bool = False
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
        self.auto_accept = float(os.environ.get("POTHOLE_AUTO_ACCEPT", meta.get("auto_accept_confidence", 0.5)))
        env_scales = os.environ.get("POTHOLE_SCALES")  # e.g. "1.0,0.4"; "1.0" = single scale
        self.scales = tuple(float(s) for s in env_scales.split(",")) if env_scales else \
            tuple(meta.get("inference_scales", DEFAULT_SCALES))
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
        boxes, confs = detect_boxes(self.model, image_bgr, self.conf, self.iou, self.imgsz,
                                    self.scales, self.device)
        dets: list[Detection] = []
        for box, conf in zip(boxes, confs):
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
            auto_accept_confidence=self.auto_accept,
            auto_accept=bool(dets) and dets[0].confidence >= self.auto_accept,
            inference_ms=int((time.perf_counter() - t0) * 1000),
            notes=notes,
        )

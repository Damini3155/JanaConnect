"""Provisional pothole severity estimation (heuristic, NOT supervised).

RDD2022 has no severity labels, so severity is *not* learned from that
dataset. This module scores each detected pothole from visible image cues and
maps the score to LOW / MEDIUM / HIGH:

  size      Box area relative to the image, corrected for perspective: a box near
            the bottom of the photo is close to the camera and looks bigger than
            a pothole of the same real size further away.
  darkness  How much darker the inside of the box is than a ring of road
            around it. Deep potholes and potholes holding water show shadow
            or a dark surface.
  edges     Density of strong edges inside the box. Broken asphalt and loose
            aggregate have ragged edges; a shallow surface dip is smooth.

score = 0.50*size + 0.30*darkness + 0.20*edges, all in 0..1.
LOW < 0.33 <= MEDIUM < 0.58 <= HIGH

The thresholds are hand-set starting values and need calibrating against
municipal engineers' ratings. `severity_confidence` measures how far the
score is from the nearest threshold, scaled by the detector's confidence.
It is NOT a calibrated probability. To replace this with a trained
classifier later, keep the `estimate()` signature unchanged.
"""
from __future__ import annotations

from dataclasses import dataclass

import cv2
import numpy as np

METHOD = "heuristic-v1"
LOW_MAX = 0.33
MEDIUM_MAX = 0.58


@dataclass
class SeverityResult:
    severity: str  # LOW | MEDIUM | HIGH
    confidence: float
    score: float
    features: dict


def _clip01(x: float) -> float:
    return float(max(0.0, min(1.0, x)))


def estimate(image_bgr: np.ndarray, box: tuple[float, float, float, float], det_conf: float) -> SeverityResult:
    h, w = image_bgr.shape[:2]
    x1, y1, x2, y2 = (int(round(v)) for v in box)
    x1, y1 = max(0, x1), max(0, y1)
    x2, y2 = min(w, x2), min(h, y2)
    bw, bh = max(1, x2 - x1), max(1, y2 - y1)

    # ── size (perspective-corrected) ──
    rel_area = (bw * bh) / float(w * h)
    y_center = (y1 + y2) / 2 / h  # 0 = top (far), 1 = bottom (near)
    depth_factor = 0.35 + 0.65 * y_center  # near objects look larger
    corrected = rel_area / (depth_factor ** 2)
    # ~1% of frame -> small, ~12%+ -> very large
    size = _clip01((np.log10(max(corrected, 1e-4)) + 2.0) / 1.1)

    gray = cv2.cvtColor(image_bgr, cv2.COLOR_BGR2GRAY)
    gray = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8)).apply(gray)  # robust in low light

    # ── darkness vs surrounding road ──
    inner = gray[y1:y2, x1:x2]
    pad = int(0.25 * max(bw, bh)) + 4
    ox1, oy1, ox2, oy2 = max(0, x1 - pad), max(0, y1 - pad), min(w, x2 + pad), min(h, y2 + pad)
    outer = gray[oy1:oy2, ox1:ox2].astype(np.float32)
    mask = np.ones(outer.shape, bool)
    mask[y1 - oy1 : y2 - oy1, x1 - ox1 : x2 - ox1] = False
    ring_mean = float(outer[mask].mean()) if mask.any() else float(gray.mean())
    inner_mean = float(inner.mean()) if inner.size else ring_mean
    darkness = _clip01((ring_mean - inner_mean) / max(ring_mean, 1.0) / 0.35)

    # ── edge density ──
    edges = cv2.Canny(cv2.GaussianBlur(inner, (3, 3), 0), 60, 160) if inner.size else np.zeros((1, 1))
    edge_density = float((edges > 0).mean())
    edginess = _clip01(edge_density / 0.18)

    score = 0.50 * size + 0.30 * darkness + 0.20 * edginess
    if score < LOW_MAX:
        sev, margin = "LOW", (LOW_MAX - score) / LOW_MAX
    elif score < MEDIUM_MAX:
        sev, margin = "MEDIUM", min(score - LOW_MAX, MEDIUM_MAX - score) / ((MEDIUM_MAX - LOW_MAX) / 2)
    else:
        sev, margin = "HIGH", (score - MEDIUM_MAX) / (1 - MEDIUM_MAX)
    conf = (0.5 + 0.45 * _clip01(margin)) * (0.6 + 0.4 * _clip01(det_conf))

    return SeverityResult(
        severity=sev,
        confidence=round(conf, 2),
        score=round(score, 3),
        features={
            "relative_area": round(rel_area, 4),
            "size_score": round(size, 3),
            "darkness_score": round(darkness, 3),
            "edge_score": round(edginess, 3),
        },
    )


def overall(severities: list[str]) -> str | None:
    """Image-level severity = worst pothole."""
    order = {"LOW": 0, "MEDIUM": 1, "HIGH": 2}
    return max(severities, key=order.__getitem__) if severities else None

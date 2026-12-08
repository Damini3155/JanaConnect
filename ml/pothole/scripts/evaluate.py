"""Evaluate the trained pothole detector on the held-out test split.

Reports, with nothing filled in by hand:
  * Precision, Recall, mAP@50 and mAP@50-95 (Ultralytics val on the test split)
  * Image-level results at the API's operating threshold: how often an image
    with a pothole gets >= 1 detection, and how often a pothole-free image is
    wrongly flagged
  * Robustness on synthetic degradations of the same test images: blur,
    low light, and blur + low light. These are generated copies, not real
    night or blurry photos.
  * The confidence threshold chosen on the validation split (best image-level F1)

Writes weights/evaluation.json, weights/model_card.json and EVALUATION.md.

Usage (from ml/pothole):
    ../.venv/Scripts/python scripts/evaluate.py --data C:/ml-data/pothole_yolo/data.yaml
"""
import argparse
import datetime
import json
import shutil
from pathlib import Path

import cv2
import numpy as np
import yaml
from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]


def degrade(img, kind):
    if kind in ("blur", "blur_lowlight"):
        img = cv2.GaussianBlur(img, (0, 0), 3.0)
    if kind in ("lowlight", "blur_lowlight"):
        img = np.clip(((img.astype(np.float32) / 255.0) ** 1.8) * 255 * 0.45, 0, 255)
        noise = np.random.default_rng(0).normal(0, 6, img.shape)
        img = np.clip(img + noise, 0, 255).astype(np.uint8)
    return img


def make_variant(data_root: Path, kind: str) -> Path:
    out = data_root / f"_eval_{kind}"
    if out.exists():
        shutil.rmtree(out)
    (out / "images" / "test").mkdir(parents=True)
    shutil.copytree(data_root / "labels" / "test", out / "labels" / "test")
    for p in sorted((data_root / "images" / "test").iterdir()):
        cv2.imwrite(str(out / "images" / "test" / p.name), degrade(cv2.imread(str(p)), kind))
    y = out / "data.yaml"
    y.write_text(f"path: {out.as_posix()}\ntrain: images/test\nval: images/test\ntest: images/test\n"
                 f"nc: 1\nnames:\n  0: pothole\n")
    return y


def box_metrics(model, data_yaml, split="test"):
    m = model.val(data=str(data_yaml), split=split, imgsz=640, batch=8, conf=0.001, iou=0.6,
                  plots=False, verbose=False)
    return {
        "precision": round(float(m.box.mp), 4),
        "recall": round(float(m.box.mr), 4),
        "mAP50": round(float(m.box.map50), 4),
        "mAP50_95": round(float(m.box.map), 4),
    }


def image_level(model, img_dir: Path, lbl_dir: Path, thresholds):
    """Per-image max confidence -> image-level metrics at each threshold."""
    rows = []
    paths = sorted(img_dir.iterdir())
    for i in range(0, len(paths), 16):
        batch = [str(p) for p in paths[i:i + 16]]
        for p, r in zip(batch, model.predict(batch, conf=0.05, imgsz=640, verbose=False)):
            has = (lbl_dir / (Path(p).stem + ".txt")).read_text().strip() != ""
            mx = float(r.boxes.conf.max()) if len(r.boxes) else 0.0
            rows.append((has, mx))
    out = {}
    for t in thresholds:
        tp = sum(1 for h, m in rows if h and m >= t)
        fn = sum(1 for h, m in rows if h and m < t)
        fp = sum(1 for h, m in rows if not h and m >= t)
        tn = sum(1 for h, m in rows if not h and m < t)
        prec = tp / (tp + fp) if tp + fp else 0.0
        rec = tp / (tp + fn) if tp + fn else 0.0
        out[round(t, 2)] = {
            "pothole_images_detected": f"{tp}/{tp + fn}",
            "image_recall": round(rec, 4),
            "image_precision": round(prec, 4),
            "image_f1": round(2 * prec * rec / (prec + rec), 4) if prec + rec else 0.0,
            "clean_images_false_alarm": f"{fp}/{fp + tn}",
            "false_alarm_rate": round(fp / (fp + tn), 4) if fp + tn else 0.0,
        }
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--weights", default=str(ROOT / "weights" / "best.pt"))
    args = ap.parse_args()

    cfg = yaml.safe_load(Path(args.data).read_text())
    data_root = Path(cfg["path"])
    model = YOLO(args.weights)
    thresholds = [round(x, 2) for x in np.arange(0.15, 0.71, 0.05)]

    # 1) choose operating threshold on VALIDATION (never on test)
    val_img = image_level(model, data_root / "images" / "val", data_root / "labels" / "val", thresholds)
    best_t = max(val_img, key=lambda t: val_img[t]["image_f1"])

    # 2) test metrics
    test_box = box_metrics(model, args.data, "test")
    test_img = image_level(model, data_root / "images" / "test", data_root / "labels" / "test", [best_t])[best_t]

    # 3) robustness on degraded copies of the test set
    robustness = {}
    for kind in ("blur", "lowlight", "blur_lowlight"):
        y = make_variant(data_root, kind)
        vroot = y.parent
        robustness[kind] = {
            **box_metrics(model, y, "test"),
            **image_level(model, vroot / "images" / "test", vroot / "labels" / "test", [best_t])[best_t],
        }
        shutil.rmtree(vroot)

    stats_path = data_root / "dataset_stats.json"
    result = {
        "evaluated_at": datetime.datetime.now().isoformat(timespec="seconds"),
        "weights": Path(args.weights).name,
        "dataset": json.loads(stats_path.read_text()) if stats_path.exists() else None,
        "test_box_metrics": test_box,
        "operating_threshold": best_t,
        "operating_threshold_chosen_on": "validation split, best image-level F1",
        "validation_image_level_by_threshold": val_img,
        "test_image_level": test_img,
        "robustness_synthetic": robustness,
    }
    wdir = Path(args.weights).parent
    (wdir / "evaluation.json").write_text(json.dumps(result, indent=2))
    card = {
        "model_version": f"pothole-yolo11s-rdd2022-{datetime.date.today():%Y%m%d}",
        "classes": ["pothole"],
        "source_dataset": "RDD2022 (D40 only)",
        "recommended_confidence": best_t,
        "severity_method": "heuristic-v1 (not trained; RDD2022 has no severity labels)",
    }
    (wdir / "model_card.json").write_text(json.dumps(card, indent=2))

    md = [
        "# Pothole model: evaluation results",
        "",
        f"Generated by `scripts/evaluate.py` on {result['evaluated_at']}. Every number below is measured; none were entered by hand.",
        "",
        "## Test split (held out)",
        "",
        "| Precision | Recall | mAP@50 | mAP@50-95 |",
        "|---|---|---|---|",
        f"| {test_box['precision']} | {test_box['recall']} | {test_box['mAP50']} | {test_box['mAP50_95']} |",
        "",
        f"Operating confidence threshold: **{best_t}** (chosen on the validation split).",
        "",
        "Image-level results at that threshold:",
        f"- Pothole photos detected: {test_img['pothole_images_detected']} (recall {test_img['image_recall']})",
        f"- Pothole-free photos wrongly flagged: {test_img['clean_images_false_alarm']} (rate {test_img['false_alarm_rate']})",
        "",
        "## Robustness (synthetic degradations of the same test images)",
        "",
        "| Condition | Precision | Recall | mAP@50 | mAP@50-95 | Image recall | False-alarm rate |",
        "|---|---|---|---|---|---|---|",
        f"| original | {test_box['precision']} | {test_box['recall']} | {test_box['mAP50']} | {test_box['mAP50_95']} | {test_img['image_recall']} | {test_img['false_alarm_rate']} |",
    ]
    for k, r in robustness.items():
        md.append(f"| {k} | {r['precision']} | {r['recall']} | {r['mAP50']} | {r['mAP50_95']} | {r['image_recall']} | {r['false_alarm_rate']} |")
    md += ["", "Blur = Gaussian sigma 3. Low light = gamma 1.8 then x0.45 brightness, plus sensor noise.", ""]
    (ROOT / "EVALUATION.md").write_text("\n".join(md), encoding="utf-8")
    print("\n".join(md))


if __name__ == "__main__":
    main()

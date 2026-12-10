"""Evaluate the trained pothole detector.

Reports, with nothing filled in by hand:
  * Precision, Recall, mAP@50 and mAP@50-95 (Ultralytics val on the test split,
    plain single-scale inference: these describe the trained weights)
  * Image-level results on the test split for two inference pipelines that use
    the same weights:
      single-scale  the image as-is
      multi-scale   the image as-is + "zoomed out" copies (see
                    pothole/detector.py). Handles close-up phone photos, where
                    the pothole fills the frame.
    Image-level = how often an image with a pothole gets >= 1 detection, and
    how often a pothole-free image is wrongly flagged.
  * Optional close-up set (--closeup): citizen-style close-up photos that are
    NOT part of RDD2022, labelled by hand (pothole / no pothole). Used only for
    reporting, never for choosing thresholds.
  * Robustness of the deployed pipeline on synthetic degradations of the test
    images: blur, low light, blur + low light (generated copies).
  * For each pipeline, two thresholds chosen on the validation split
    (never on test or the close-up set):
      detection    the most recall while flagging at most 20% of pothole-free
                   road photos -> "possible pothole", sent to admin review
      auto-accept  the lowest confidence that flags at most 1% of pothole-free
                   road photos -> registered as a pothole automatically

Writes weights/evaluation.json, weights/model_card.json and EVALUATION.md.

Usage (from ml/pothole):
    ../.venv/Scripts/python scripts/evaluate.py --data C:/ml-data/pothole_yolo/data.yaml \
        [--closeup C:/ml-data/closeup_eval/labels.json] [--scales 1.0 0.4]
"""
import argparse
import datetime
import json
import shutil
import sys
from pathlib import Path

import cv2
import numpy as np
import yaml
from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from pothole.detector import DEFAULT_SCALES, PotholeDetector, detect_boxes  # noqa: E402

THRESHOLDS = [round(x, 2) for x in np.arange(0.05, 0.81, 0.05)]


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


def max_conf(model, path: Path, scales) -> float:
    img = PotholeDetector.load_image(path.read_bytes())  # same decoding as the API
    _, confs = detect_boxes(model, img, conf=0.05, scales=scales)
    return float(confs.max()) if len(confs) else 0.0


def rates(rows, thresholds):
    """rows = [(has_pothole, max_conf)] -> image-level metrics per threshold."""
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


def split_rows(model, img_dir: Path, lbl_dir: Path, scales):
    return [((lbl_dir / (p.stem + ".txt")).read_text().strip() != "", max_conf(model, p, scales))
            for p in sorted(img_dir.iterdir())]


def choose_thresholds(val):
    ok = [t for t in THRESHOLDS if val[t]["false_alarm_rate"] <= 0.20]
    det_t = max(ok, key=lambda t: (val[t]["image_recall"], -t))
    strict = [t for t in THRESHOLDS if val[t]["false_alarm_rate"] <= 0.01]
    auto_t = min(strict) if strict else max(THRESHOLDS)
    return det_t, auto_t


def cell(r):
    return f"{r['pothole_images_detected']} ({r['image_recall']})", f"{r['clean_images_false_alarm']} ({r['false_alarm_rate']})"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--weights", default=str(ROOT / "weights" / "best.pt"))
    ap.add_argument("--closeup", help="labels.json: [{file, pothole: bool, ...}] of close-up photos")
    ap.add_argument("--scales", type=float, nargs="+", default=list(DEFAULT_SCALES),
                    help="scales of the deployed multi-scale pipeline")
    args = ap.parse_args()

    cfg = yaml.safe_load(Path(args.data).read_text())
    data_root = Path(cfg["path"])
    model = YOLO(args.weights)
    closeup = json.loads(Path(args.closeup).read_text()) if args.closeup else None
    if closeup:
        cdir = Path(args.closeup).parent
        closeup = [c for c in closeup if c.get("pothole") is not None]

    deployed = "multi-scale" if len(args.scales) > 1 else "single-scale"
    pipelines = {"single-scale": (1.0,), "multi-scale": tuple(args.scales)}
    per_pipeline = {}
    # deployed pipeline first, so its thresholds are known early
    for name in sorted(pipelines, key=lambda n: n != deployed):
        scales = pipelines[name]
        print(f"[{name}] scales={scales}", flush=True)
        val = rates(split_rows(model, data_root / "images" / "val", data_root / "labels" / "val", scales), THRESHOLDS)
        det_t, auto_t = choose_thresholds(val)
        test = rates(split_rows(model, data_root / "images" / "test", data_root / "labels" / "test", scales),
                     [det_t, auto_t])
        entry = {
            "scales": list(scales),
            "detection_threshold": det_t,
            "auto_accept_threshold": auto_t,
            "validation_by_threshold": val,
            "test_detection": test[det_t],
            "test_auto_accept": test[auto_t],
        }
        if closeup:
            per_image = [{"file": c["file"], "pothole": c["pothole"], "max_conf": round(max_conf(model, cdir / c["file"], scales), 3)}
                         for c in closeup]
            cr = rates([(p["pothole"], p["max_conf"]) for p in per_image], [det_t, auto_t])
            entry["closeup_detection"], entry["closeup_auto_accept"] = cr[det_t], cr[auto_t]
            entry["closeup_per_image"] = per_image
        per_pipeline[name] = entry
        print(f"[{name}] detection={det_t} auto_accept={auto_t} | test {test[det_t]} | test auto {test[auto_t]}"
              + (f" | closeup {entry['closeup_detection']} | closeup auto {entry['closeup_auto_accept']}" if closeup else ""),
              flush=True)
    per_pipeline = {n: per_pipeline[n] for n in pipelines}  # stable order in outputs

    dep = per_pipeline[deployed]
    test_box = box_metrics(model, args.data, "test")

    robustness = {}
    for kind in ("blur", "lowlight", "blur_lowlight"):
        y = make_variant(data_root, kind)
        vroot = y.parent
        rows = split_rows(model, vroot / "images" / "test", vroot / "labels" / "test", pipelines[deployed])
        robustness[kind] = {**box_metrics(model, y, "test"), **rates(rows, [dep["detection_threshold"]])[dep["detection_threshold"]]}
        shutil.rmtree(vroot)

    stats_path = data_root / "dataset_stats.json"
    result = {
        "evaluated_at": datetime.datetime.now().isoformat(timespec="seconds"),
        "weights": Path(args.weights).name,
        "dataset": json.loads(stats_path.read_text()) if stats_path.exists() else None,
        "test_box_metrics_single_scale": test_box,
        "threshold_rules": {
            "detection": "validation: max image recall with false-alarm rate <= 20%",
            "auto_accept": "validation: lowest threshold with false-alarm rate <= 1%",
        },
        "deployed_pipeline": deployed,
        "pipelines": per_pipeline,
        "closeup_set": None if not closeup else {
            "labels_file": Path(args.closeup).name,
            "pothole_photos": sum(1 for c in closeup if c["pothole"]),
            "pothole_free_photos": sum(1 for c in closeup if not c["pothole"]),
        },
        "robustness_synthetic_deployed": robustness,
        # kept for older readers
        "operating_threshold": dep["detection_threshold"],
        "auto_accept_threshold": dep["auto_accept_threshold"],
    }
    wdir = Path(args.weights).parent
    (wdir / "evaluation.json").write_text(json.dumps(result, indent=2))
    card = {
        "model_version": f"pothole-yolo11s-rdd2022-{datetime.date.today():%Y%m%d}" + ("-ms" if deployed == "multi-scale" else ""),
        "classes": ["pothole"],
        "source_dataset": "RDD2022 (D40 only)",
        "inference_scales": list(pipelines[deployed]),
        "recommended_confidence": dep["detection_threshold"],
        "auto_accept_confidence": dep["auto_accept_threshold"],
        "severity_method": "heuristic-v1 (not trained; RDD2022 has no severity labels)",
    }
    (wdir / "model_card.json").write_text(json.dumps(card, indent=2))

    md = [
        "# Pothole model: evaluation results",
        "",
        f"Generated by `scripts/evaluate.py` on {result['evaluated_at']}. Every number below is measured; none were entered by hand.",
        "",
        "## Test split (held out): box metrics",
        "",
        "Ultralytics validation of the trained weights, plain single-scale inference.",
        "",
        "| Precision | Recall | mAP@50 | mAP@50-95 |",
        "|---|---|---|---|",
        f"| {test_box['precision']} | {test_box['recall']} | {test_box['mAP50']} | {test_box['mAP50_95']} |",
        "",
        "## Photo-level results",
        "",
        "Same weights, two inference pipelines. **multi-scale** also runs the photo shrunk to "
        f"{', '.join(str(s) for s in pipelines['multi-scale'] if s < 1)} of the frame on a grey canvas, so a close-up "
        "pothole looks the size of the potholes in RDD2022 (photos taken from vehicles). "
        f"The API uses **{deployed}**.",
        "",
        "Thresholds were chosen per pipeline on the validation split, then applied unchanged to test "
        "and to the close-up set. Detection = possible pothole, sent to admin review. "
        "Auto-accept = registered as a pothole automatically.",
        "",
        "| Pipeline | Threshold | RDD2022 test: pothole photos detected | RDD2022 test: pothole-free flagged |"
        + (" Close-up: pothole photos detected | Close-up: pothole-free flagged |" if closeup else ""),
        "|---|---|---|---|" + ("---|---|" if closeup else ""),
    ]
    for name, e in per_pipeline.items():
        for label, key, t in (("detection", "detection", e["detection_threshold"]),
                              ("auto-accept", "auto_accept", e["auto_accept_threshold"])):
            d, f = cell(e[f"test_{key}"])
            row = f"| {name} | {label} **{t}** | {d} | {f} |"
            if closeup:
                cd, cf = cell(e[f"closeup_{key}"])
                row += f" {cd} | {cf} |"
            md.append(row)
    md += [
        "",
        "RDD2022 pothole-free test photos are road photos (clean roads or roads with only cracks), so they are hard negatives.",
    ]
    if closeup:
        cs = result["closeup_set"]
        md += [
            "",
            f"Close-up set: {cs['pothole_photos']} pothole photos and {cs['pothole_free_photos']} pothole-free photos "
            "(asphalt, cracked roads, garbage) from Wikimedia Commons, labelled by hand, not part of RDD2022 and "
            "not used to choose thresholds. Sources are listed in the labels file. It is small, so treat it as a "
            "sanity check, not a benchmark.",
        ]
    md += [
        "",
        f"## Robustness ({deployed} pipeline, synthetic degradations of the test images)",
        "",
        "| Condition | Precision | Recall | mAP@50 | mAP@50-95 | Photo recall | False-alarm rate |",
        "|---|---|---|---|---|---|---|",
        f"| original | {test_box['precision']} | {test_box['recall']} | {test_box['mAP50']} | {test_box['mAP50_95']} | "
        f"{dep['test_detection']['image_recall']} | {dep['test_detection']['false_alarm_rate']} |",
    ]
    for k, r in robustness.items():
        md.append(f"| {k} | {r['precision']} | {r['recall']} | {r['mAP50']} | {r['mAP50_95']} | {r['image_recall']} | {r['false_alarm_rate']} |")
    md += ["", "Box columns: single-scale Ultralytics validation. Photo columns: the deployed pipeline at its detection threshold.",
           "Blur = Gaussian sigma 3. Low light = gamma 1.8 then x0.45 brightness, plus sensor noise.", ""]
    (ROOT / "EVALUATION.md").write_text("\n".join(md), encoding="utf-8")
    print("\n".join(md))


if __name__ == "__main__":
    main()

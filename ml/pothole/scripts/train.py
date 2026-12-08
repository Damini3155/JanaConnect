"""Train the single-class pothole YOLO detector.

Usage (from ml/pothole):
    ../.venv/Scripts/python scripts/train.py --data C:/ml-data/pothole_yolo/data.yaml

Augmentation (Ultralytics built-in, plus Albumentations when installed):
  * mosaic, mixup, random scale / translate, horizontal flip
  * strong HSV value jitter, which simulates low-light and over-exposed photos
  * Albumentations adds Blur / MedianBlur / CLAHE / ToGray at low probability,
    which simulates shaky or low-quality phone photos
No vertical flip or rotation: road photos always have the sky at the top.
"""
import argparse
import shutil
import sys
from pathlib import Path

from ultralytics import YOLO

ROOT = Path(__file__).resolve().parents[1]


def keep_awake() -> None:
    """Stop Windows idle-sleep while this process runs (reverts automatically on exit).
    Closing the laptop lid can still suspend the machine."""
    if sys.platform == "win32":
        import ctypes

        ES_CONTINUOUS, ES_SYSTEM_REQUIRED = 0x80000000, 0x00000001
        ctypes.windll.kernel32.SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED)


def main():
    keep_awake()
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--model", default="yolo11s.pt", help="pretrained COCO checkpoint to fine-tune")
    ap.add_argument("--epochs", type=int, default=60)
    ap.add_argument("--imgsz", type=int, default=640)
    ap.add_argument("--batch", type=int, default=8)  # fits a 4 GB GPU
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--name", default="pothole_yolo11s")
    ap.add_argument("--resume", action="store_true")
    args = ap.parse_args()

    runs = ROOT / "runs"
    if args.resume:
        model = YOLO(str(runs / args.name / "weights" / "last.pt"))
        model.train(resume=True)
    else:
        model = YOLO(args.model)
        model.train(
            data=args.data,
            epochs=args.epochs,
            imgsz=args.imgsz,
            batch=args.batch,
            workers=args.workers,
            project=str(runs),
            name=args.name,
            exist_ok=True,
            seed=42,
            deterministic=False,
            patience=15,
            cos_lr=True,
            single_cls=True,
            # augmentation
            hsv_h=0.015, hsv_s=0.6, hsv_v=0.55,
            degrees=0.0, translate=0.1, scale=0.5, shear=0.0, perspective=0.0,
            flipud=0.0, fliplr=0.5,
            mosaic=1.0, mixup=0.1, close_mosaic=10,
            plots=True,
        )

    best = runs / args.name / "weights" / "best.pt"
    dest = ROOT / "weights" / "best.pt"
    dest.parent.mkdir(exist_ok=True)
    shutil.copy2(best, dest)
    print(f"Copied {best} -> {dest}")


if __name__ == "__main__":
    main()

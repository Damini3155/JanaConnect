"""Train the single-class pothole YOLO detector.

Usage (from ml/pothole):
    ../.venv/Scripts/python scripts/train.py --data C:/ml-data/pothole_yolo/data.yaml

Fine-tune the RDD2022 model with citizen-style web photos as well
(see prepare_web_dataset.py), saving a candidate to evaluate first:
    ../.venv/Scripts/python scripts/train.py --data C:/ml-data/pothole_mix.yaml
        --model weights/best.pt --epochs 12 --patience 6 --close-mosaic 4
        --optimizer SGD --lr0 0.002 --warmup-epochs 1 --workers 2
        --name pothole_mix_ft2 --dest weights/candidates/best_mix.pt
    (one command; split here for reading)
A full learning rate (0.01) made the model forget much of RDD2022 within a few
epochs (val mAP@50 0.525 -> 0.370), hence the low lr0 for fine-tuning.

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
    """Keep the system and display on while this process runs (reverts automatically
    on exit). The display flag matters on Modern Standby laptops: they enter standby
    as soon as the screen times out. Closing the lid can still suspend the machine."""
    if sys.platform == "win32":
        import ctypes

        ES_CONTINUOUS, ES_SYSTEM_REQUIRED, ES_DISPLAY_REQUIRED = 0x80000000, 0x00000001, 0x00000002
        ctypes.windll.kernel32.SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED)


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
    ap.add_argument("--patience", type=int, default=15)
    ap.add_argument("--optimizer", default="auto")
    ap.add_argument("--lr0", type=float, default=0.01, help="lower (e.g. 0.002) when fine-tuning an already trained model")
    ap.add_argument("--warmup-epochs", type=float, default=3.0)
    ap.add_argument("--close-mosaic", type=int, default=10)
    ap.add_argument("--dest", default=str(ROOT / "weights" / "best.pt"),
                    help="where to copy best.pt; use a candidate path to evaluate before deploying")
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
            patience=args.patience,
            optimizer=args.optimizer, lr0=args.lr0, warmup_epochs=args.warmup_epochs,
            cos_lr=True,
            single_cls=True,
            # augmentation
            hsv_h=0.015, hsv_s=0.6, hsv_v=0.55,
            degrees=0.0, translate=0.1, scale=0.5, shear=0.0, perspective=0.0,
            flipud=0.0, fliplr=0.5,
            mosaic=1.0, mixup=0.1, close_mosaic=args.close_mosaic,
            plots=True,
        )

    best = runs / args.name / "weights" / "best.pt"
    dest = Path(args.dest)
    dest.parent.mkdir(exist_ok=True)
    shutil.copy2(best, dest)
    print(f"Copied {best} -> {dest}")


if __name__ == "__main__":
    main()

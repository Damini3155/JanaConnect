"""Add web-collected, citizen-style pothole photos to the training data.

Source: "Pothole Dataset" (Chitale et al., IVCNZ 2020), 1,243 images
collected from the web, YOLO labels, one class (pothole), MIT-licensed repo:
https://github.com/jaygala24/pothole-detection (release v1.0.0).

RDD2022 photos are taken from vehicles, so its potholes are small and far
away; citizens photograph potholes up close. This set covers that view.

Near-duplicate images (same photo re-posted at other sizes) are grouped by a
difference hash and each group is kept inside one split, so test images are
never near-copies of training images. Split 80/10/10, seed 42.

Usage (from ml/pothole):
    ../.venv/Scripts/python scripts/prepare_web_dataset.py \
        --src "C:/ml-data/jaygala_raw/extracted/Pothole Dataset" --out C:/ml-data/web_pothole
"""
import argparse
import json
import random
import shutil
from pathlib import Path

import cv2
import numpy as np


def dhash(path: Path):
    im = cv2.imdecode(np.fromfile(str(path), np.uint8), cv2.IMREAD_GRAYSCALE)
    if im is None:
        return None
    s = cv2.resize(im, (17, 16), interpolation=cv2.INTER_AREA)
    return np.packbits((s[:, 1:] > s[:, :-1]).flatten())


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--max-hamming", type=int, default=12)
    args = ap.parse_args()
    src, out = Path(args.src), Path(args.out)

    items = []
    for img in sorted(src.glob("*.jpg")):
        lbl = img.with_suffix(".txt")
        rows = [r.split() for r in lbl.read_text().strip().splitlines() if r.strip()] if lbl.exists() else []
        if not rows or any(len(r) != 5 for r in rows):
            continue
        h = dhash(img)
        if h is not None:
            items.append((img, lbl, h))

    # union-find over near-duplicate pairs
    parent = list(range(len(items)))
    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    hashes = np.stack([h for _, _, h in items])
    bits = np.unpackbits(hashes, axis=1)
    for i in range(len(items)):
        d = (bits[i + 1:] != bits[i]).sum(1)
        for j in np.nonzero(d <= args.max_hamming)[0]:
            parent[find(i)] = find(i + 1 + j)
    groups = {}
    for i in range(len(items)):
        groups.setdefault(find(i), []).append(i)
    group_list = sorted(groups.values(), key=lambda g: items[g[0]][0].name)
    random.Random(42).shuffle(group_list)

    n = len(items)
    split_of = {}
    count = {"train": 0, "val": 0, "test": 0}
    for g in group_list:
        s = "test" if count["test"] < 0.1 * n else "val" if count["val"] < 0.1 * n else "train"
        for i in g:
            split_of[i] = s
        count[s] += len(g)

    if out.exists():
        shutil.rmtree(out)
    boxes = {"train": 0, "val": 0, "test": 0}
    for i, (img, lbl, _) in enumerate(items):
        s = split_of[i]
        (out / "images" / s).mkdir(parents=True, exist_ok=True)
        (out / "labels" / s).mkdir(parents=True, exist_ok=True)
        name = "web_" + img.stem
        shutil.copy2(img, out / "images" / s / f"{name}.jpg")
        rows = [r for r in lbl.read_text().strip().splitlines() if r.strip()]
        (out / "labels" / s / f"{name}.txt").write_text("\n".join(rows) + "\n")
        boxes[s] += len(rows)

    stats = {
        "source": "Pothole Dataset, Chitale et al. IVCNZ 2020 (github.com/jaygala24/pothole-detection, MIT)",
        "images": n,
        "near_duplicate_groups_with_2plus": sum(1 for g in group_list if len(g) > 1),
        "images_per_split": count,
        "boxes_per_split": boxes,
        "negatives": 0,
    }
    (out / "dataset_stats.json").write_text(json.dumps(stats, indent=2))
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()

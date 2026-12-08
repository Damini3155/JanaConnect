"""Build the pothole-only YOLO dataset from RDD2022.

* Keeps only D40 (pothole) boxes; D00 / D10 / D20 (cracks) are ignored.
* One class: 0 = pothole.
* Images with at least one pothole are positives. A sample of images without
  potholes (plain road and roads with only cracks — hard negatives, so the
  model learns that a crack is not a pothole) is added with empty label files.
* Split per country, 80 / 10 / 10 (train / val / test), fixed seed.
* Writes data.yaml and dataset_stats.json.

Usage:
    python prepare_dataset.py --rdd C:/ml-data/rdd2022/RDD2022 --out C:/ml-data/pothole_yolo
"""
import argparse
import json
import os
import random
import shutil
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict

POTHOLE = "D40"


def parse_voc(xml_path):
    root = ET.parse(xml_path).getroot()
    fname = root.findtext("filename")
    w = int(float(root.findtext("size/width") or 0))
    h = int(float(root.findtext("size/height") or 0))
    labels, boxes = [], []
    for obj in root.findall("object"):
        name = (obj.findtext("name") or "").strip()
        labels.append(name)
        if name != POTHOLE:
            continue
        bb = obj.find("bndbox")
        x1, y1, x2, y2 = (float(bb.findtext(k)) for k in ("xmin", "ymin", "xmax", "ymax"))
        boxes.append((x1, y1, x2, y2))
    return fname, w, h, labels, boxes


def to_yolo(box, w, h):
    x1, y1, x2, y2 = box
    x1, x2 = max(0.0, min(x1, x2)), min(float(w), max(x1, x2))
    y1, y2 = max(0.0, min(y1, y2)), min(float(h), max(y1, y2))
    bw, bh = x2 - x1, y2 - y1
    if bw < 2 or bh < 2:  # degenerate annotation
        return None
    return f"0 {(x1 + bw / 2) / w:.6f} {(y1 + bh / 2) / h:.6f} {bw / w:.6f} {bh / h:.6f}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rdd", required=True, help="folder containing <Country>/train/...")
    ap.add_argument("--out", required=True)
    ap.add_argument("--neg-ratio", type=float, default=0.30,
                    help="negatives as a fraction of positives (per country)")
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()
    rng = random.Random(args.seed)

    if os.path.exists(args.out):
        shutil.rmtree(args.out)
    for split in ("train", "val", "test"):
        os.makedirs(os.path.join(args.out, "images", split))
        os.makedirs(os.path.join(args.out, "labels", split))

    stats = {"source": "RDD2022 (train folders)", "class": "pothole (RDD2022 D40)", "countries": {},
             "splits": defaultdict(lambda: Counter())}

    for country in sorted(os.listdir(args.rdd)):
        xml_dir = os.path.join(args.rdd, country, "train", "annotations", "xmls")
        img_dir = os.path.join(args.rdd, country, "train", "images")
        if not os.path.isdir(xml_dir):
            continue
        pos, neg_crack, neg_clean = [], [], []
        label_counts = Counter()
        for x in sorted(os.listdir(xml_dir)):
            if not x.endswith(".xml"):
                continue
            fname, w, h, labels, boxes = parse_voc(os.path.join(xml_dir, x))
            img = os.path.join(img_dir, fname or x.replace(".xml", ".jpg"))
            if not os.path.exists(img) or w == 0 or h == 0:
                continue
            label_counts.update(labels)
            lines = [l for l in (to_yolo(b, w, h) for b in boxes) if l]
            if lines:
                pos.append((img, lines))
            elif labels:
                neg_crack.append((img, []))
            else:
                neg_clean.append((img, []))

        # Negatives: half hard (cracks only), half clean road where possible.
        n_neg = int(len(pos) * args.neg_ratio)
        rng.shuffle(neg_crack)
        rng.shuffle(neg_clean)
        take_clean = min(len(neg_clean), n_neg // 2)
        negs = neg_clean[:take_clean] + neg_crack[: n_neg - take_clean]

        items = [(p, "pos") for p in pos] + [(n, "neg") for n in negs]
        rng.shuffle(items)
        n = len(items)
        n_val, n_test = int(n * 0.1), int(n * 0.1)
        splits = {"test": items[:n_test], "val": items[n_test:n_test + n_val], "train": items[n_test + n_val:]}

        for split, rows in splits.items():
            for (img, lines), kind in rows:
                base = f"{country}_{os.path.basename(img)}"
                shutil.copy2(img, os.path.join(args.out, "images", split, base))
                with open(os.path.join(args.out, "labels", split, os.path.splitext(base)[0] + ".txt"), "w") as f:
                    f.write("\n".join(lines) + ("\n" if lines else ""))
                s = stats["splits"][split]
                s["images"] += 1
                s["positive_images" if kind == "pos" else "negative_images"] += 1
                s["potholes"] += len(lines)

        stats["countries"][country] = {
            "annotated_images": len(pos) + len(neg_crack) + len(neg_clean),
            "pothole_images": len(pos),
            "pothole_boxes": sum(len(l) for _, l in pos),
            "negatives_used": len(negs),
            "all_labels_in_source": dict(label_counts),
        }
        print(f"{country}: {len(pos)} pothole images, {len(negs)} negatives used")

    stats["splits"] = {k: dict(v) for k, v in stats["splits"].items()}
    with open(os.path.join(args.out, "dataset_stats.json"), "w") as f:
        json.dump(stats, f, indent=2)
    with open(os.path.join(args.out, "data.yaml"), "w") as f:
        f.write(
            f"# Pothole-only dataset built from RDD2022 (class D40)\n"
            f"path: {os.path.abspath(args.out).replace(os.sep, '/')}\n"
            f"train: images/train\nval: images/val\ntest: images/test\n"
            f"nc: 1\nnames:\n  0: pothole\n"
        )
    print(json.dumps(stats["splits"], indent=2))


if __name__ == "__main__":
    main()

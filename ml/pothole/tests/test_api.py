"""End-to-end API tests on real held-out RDD2022 test images.

Case selection is automatic, from the label files of the prepared test split:
  one pothole, multiple potholes, no pothole, a small pothole, a large pothole,
  plus blurred and low-light versions of a pothole image.
The test writes the API responses to tests/api_test_results.json, so the
results can be inspected and are not just asserted.

Run (from ml/pothole):
    ../.venv/Scripts/python -m pytest tests -s --data C:/ml-data/pothole_yolo
"""
import json
from pathlib import Path

import cv2
import pytest
from fastapi.testclient import TestClient

ROOT = Path(__file__).resolve().parents[1]
RESULTS = {}




@pytest.fixture(scope="session")
def client():
    from api.server import app

    with TestClient(app) as c:
        yield c


@pytest.fixture(scope="session")
def cases(request):
    data = Path(request.config.getoption("--data"))
    lbl_dir, img_dir = data / "labels" / "test", data / "images" / "test"
    rows = []
    for lbl in sorted(lbl_dir.glob("*.txt")):
        boxes = [list(map(float, l.split()[1:])) for l in lbl.read_text().splitlines() if l.strip()]
        img = next(img_dir.glob(lbl.stem + ".*"))
        rows.append((img, boxes))
    one = [r for r in rows if len(r[1]) == 1]
    multi = sorted([r for r in rows if len(r[1]) >= 3], key=lambda r: -len(r[1]))
    none = [r for r in rows if not r[1]]
    area = lambda r: max(b[2] * b[3] for b in r[1])
    sized = sorted(one, key=area)
    return {
        "one_pothole": one[len(one) // 2],
        "multiple_potholes": multi[0],
        "no_pothole": none[0],
        "no_pothole_2": none[len(none) // 2],
        "small_pothole": sized[len(sized) // 10],
        "large_pothole": sized[-1],
    }


def post(client, path_or_bytes, name):
    data = path_or_bytes if isinstance(path_or_bytes, bytes) else Path(path_or_bytes).read_bytes()
    r = client.post("/v1/pothole/detect", files={"image": ("photo.jpg", data, "image/jpeg")})
    assert r.status_code == 200, r.text
    body = r.json()
    RESULTS[name] = {k: body[k] for k in ("detected", "category", "total_potholes", "overall_severity",
                                          "max_confidence", "notes")}
    RESULTS[name]["detections"] = [
        {k: d[k] for k in ("confidence", "severity", "severity_confidence", "bounding_box")}
        for d in body["detections"]]
    return body


def check_schema(body):
    for key in ("detected", "category", "total_potholes", "detections", "image_width", "image_height"):
        assert key in body
    assert body["total_potholes"] == len(body["detections"])
    assert body["category"] == ("POTHOLE" if body["detected"] else None)
    for d in body["detections"]:
        x1, y1, x2, y2 = d["bounding_box"]
        assert 0 <= x1 < x2 <= body["image_width"] and 0 <= y1 < y2 <= body["image_height"]
        assert 0 < d["confidence"] <= 1
        assert d["severity"] in ("LOW", "MEDIUM", "HIGH")


def test_health(client):
    assert client.get("/health").json()["status"] == "ok"


@pytest.mark.parametrize("name", ["one_pothole", "multiple_potholes", "no_pothole", "no_pothole_2",
                                  "small_pothole", "large_pothole"])
def test_case(client, cases, name):
    img, boxes = cases[name]
    body = post(client, img, name)
    check_schema(body)
    RESULTS[name]["ground_truth_potholes"] = len(boxes)
    RESULTS[name]["image"] = img.name
    # Record, don't over-assert: a model can legitimately miss a case.
    RESULTS[name]["matches_ground_truth_presence"] = body["detected"] == bool(boxes)


@pytest.mark.parametrize("kind", ["blur", "lowlight"])
def test_degraded(client, cases, kind):
    img, boxes = cases["one_pothole"]
    im = cv2.imread(str(img))
    if kind == "blur":
        im = cv2.GaussianBlur(im, (0, 0), 3.0)
    else:
        im = (im.astype("float32") * 0.25).clip(0, 255).astype("uint8")
    ok, buf = cv2.imencode(".jpg", im)
    body = post(client, buf.tobytes(), f"one_pothole_{kind}")
    check_schema(body)
    RESULTS[f"one_pothole_{kind}"]["ground_truth_potholes"] = len(boxes)
    RESULTS[f"one_pothole_{kind}"]["matches_ground_truth_presence"] = body["detected"] == bool(boxes)


def test_rejects_garbage_upload(client):
    r = client.post("/v1/pothole/detect", files={"image": ("x.jpg", b"not an image", "image/jpeg")})
    assert r.status_code == 415


def teardown_module(_):
    (ROOT / "tests" / "api_test_results.json").write_text(json.dumps(RESULTS, indent=2))
    print(json.dumps(RESULTS, indent=2))

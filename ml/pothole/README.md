# JanaConnect pothole detection model

This is a separate module. The Flutter app works without it. When the API is running and the app is built with its URL, every complaint photo is also checked by this model.

```
ml/pothole/
├── pothole/detector.py      YOLO wrapper: boxes, confidence, count, image notes
├── pothole/severity.py      provisional severity estimate, LOW / MEDIUM / HIGH (heuristic)
├── api/server.py            FastAPI inference API
├── scripts/fetch_rdd2022.py downloads only the needed RDD2022 parts from Figshare
├── scripts/prepare_dataset.py  keeps D40 only, converts to YOLO format, splits, adds negatives, writes data.yaml
├── scripts/train.py         training (YOLO11s, single class "pothole")
├── scripts/evaluate.py      Precision / Recall / mAP@50 / mAP@50-95, threshold, robustness
├── tests/test_api.py        API tests on real held-out images
├── weights/best.pt          trained model
├── weights/model_card.json  version + detection / auto-accept thresholds (read by the API)
├── weights/evaluation.json  full measured results
├── EVALUATION.md            results summary (generated, never edited by hand)
├── tests/api_test_results.json  responses recorded by the API tests
├── start_api.bat            start the API (double-click)
├── scripts/keep_awake.py    keeps Windows awake until a given process ends
└── scripts/resume_training.bat  continue training after an interruption
```

## How it connects to the app

The app has no separate server. Complaints are stored on the phone and the AI pipeline runs in the app (`lib/features/ai/services/ai_orchestrator.dart`). Integration points:

| Step | Where |
|---|---|
| Citizen photo → API (multipart `image`) | `lib/features/ai/services/pothole_detection_service.dart` |
| Combine model result with the existing classifier | `lib/features/ai/services/pothole_decision.dart`, called from `ai_orchestrator.dart` |
| Stored in existing fields | `category`, `aiAnalysis.confidence`, `priority`, `aiAnalysis.severityScore`; full model output in `aiAnalysis.pothole` (the same complaints table, new optional key) |
| Shown in the app | Complaint detail → AI card (count, severity, boxes on the photo); submit confirmation; admin Review Queue |

Decision rules:

| Model result | What the app does |
|---|---|
| API not configured or unreachable | Existing workflow, unchanged |
| Confident pothole: max confidence ≥ auto-accept threshold (**0.55**) | Category **Road Damage / Pothole**; priority from severity: LOW→low, MEDIUM→medium, HIGH→high, HIGH with 3+ potholes→critical. Admin review only if the citizen or classifier clearly said something else |
| Possible pothole: detection threshold (**0.20**) ≤ confidence < 0.55 | Never auto-accepted; sent to the admin Review Queue. Becomes Road Damage only if nothing else specific was found; otherwise the existing category is kept |
| No pothole | Never registered as a pothole. Other categories continue as before. A "road damage" guess from text alone goes to review. |

Both thresholds are chosen on the validation split by `evaluate.py` and shipped in `weights/model_card.json`. The API returns them, so retraining can change them without an app update.

API response (`POST /v1/pothole/detect`):

```json
{
  "detected": true,
  "category": "POTHOLE",
  "total_potholes": 2,
  "detections": [
    {"confidence": 0.94, "bounding_box": [120, 80, 350, 280], "severity": "HIGH",
     "severity_confidence": 0.81, "severity_score": 0.66, "severity_features": {"...": 0}}
  ],
  "overall_severity": "HIGH",
  "max_confidence": 0.94,
  "image_width": 1280, "image_height": 960,
  "model_version": "pothole-yolo11s-rdd2022-YYYYMMDD",
  "severity_method": "heuristic-v1",
  "confidence_threshold": 0.2,
  "auto_accept_confidence": 0.55,
  "auto_accept": true,
  "inference_ms": 48,
  "notes": ["low_light"]
}
```

`bounding_box` is `[x1, y1, x2, y2]` in pixels of the photo after EXIF rotation.

## Severity

RDD2022 has no severity labels, so severity is **not** trained on it. `severity.py` scores each box from visible cues:

- perspective-corrected size
- how dark it is compared with the surrounding road (depth, shadow or water)
- edge roughness

The thresholds are hand-set and should be calibrated against engineers' ratings. `severity_confidence` is a margin-based heuristic, not a probability. To swap in a trained classifier later, keep `estimate()`'s signature.

## Running the API

Double-click `ml/pothole/start_api.bat`, or:

```bash
cd ml/pothole
../.venv/Scripts/python -m uvicorn api.server:app --host 0.0.0.0 --port 8000
```

The app accepts a comma-separated list of API addresses and uses the first that answers:

```bash
flutter build apk --release --dart-define=POTHOLE_API_URL=http://127.0.0.1:8000,http://192.168.0.103:8000
```

- **USB (no network setup):** connect the phone by USB, run `adb reverse tcp:8000 tcp:8000`, and the app reaches the PC at `127.0.0.1:8000`. Run the command again after every reconnect.
- **Wi-Fi:** phone and PC on the same network. Windows must allow incoming connections to port 8000. On a network set to "Public" this needs the firewall prompt accepted, or the network switched to "Private".
- If neither address answers, the app uses its existing classifier. Shared APKs on other people's phones do this until the API is hosted on a public server.

Quick check from the PC:

```bash
curl -F "image=@some_road.jpg" http://localhost:8000/v1/pothole/detect
```

## Reproducing training

```bash
python -m venv ml/.venv
ml/.venv/Scripts/python -m pip install torch torchvision --index-url https://download.pytorch.org/whl/cu128
ml/.venv/Scripts/python -m pip install -r ml/pothole/requirements.txt
cd ml/pothole
../.venv/Scripts/python scripts/fetch_rdd2022.py --out C:/ml-data/rdd2022
../.venv/Scripts/python scripts/prepare_dataset.py --rdd C:/ml-data/rdd2022 --out C:/ml-data/pothole_yolo
../.venv/Scripts/python scripts/train.py --data C:/ml-data/pothole_yolo/data.yaml
../.venv/Scripts/python scripts/evaluate.py --data C:/ml-data/pothole_yolo/data.yaml
../.venv/Scripts/python -m pytest tests -s --data C:/ml-data/pothole_yolo
```

The prepared dataset is kept outside the repo (`C:/ml-data/pothole_yolo`) because of its size. `prepare_dataset.py` rebuilds it exactly (fixed seed).

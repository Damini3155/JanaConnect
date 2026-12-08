import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))


def pytest_addoption(parser):
    parser.addoption("--data", default="C:/ml-data/pothole_yolo", help="prepared YOLO dataset folder")

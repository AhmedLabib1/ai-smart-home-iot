"""Time offline model stages on synthetic input without collecting face data."""

import platform
from time import perf_counter_ns

import cv2
import numpy as np

from .face_engine import FaceEngine
from .liveness import PassiveCheck


def main():
    engine, passive = FaceEngine(), PassiveCheck()
    frame = np.random.default_rng(42).integers(0, 256, (480, 640, 3), dtype=np.uint8)
    # Fixed box and landmarks allow feature extraction without a human subject.
    row = np.array([220, 135, 145, 175, 254, 205, 317, 205, 285, 235,
                    261, 265, 311, 265, 1], dtype=np.float32)
    times = []
    for index in range(55):
        start = perf_counter_ns()
        engine.detect_faces(frame)
        detect = perf_counter_ns()
        engine.extract_embedding(frame, row)
        embed = perf_counter_ns()
        passive.score(frame, row)
        end = perf_counter_ns()
        if index >= 5:
            times.append([(detect-start)/1e6, (embed-detect)/1e6, (end-embed)/1e6, (end-start)/1e6])
    print(platform.platform(), platform.processor(), "OpenCV", cv2.__version__)
    print("50 warm CPU samples, 640x480 synthetic input, milliseconds")
    for label, column in zip(("YuNet", "SFace + quality", "MiniFAS", "all stages"), np.array(times).T):
        print(f"{label:16} median={np.median(column):.2f}  p95={np.percentile(column, 95):.2f}")


if __name__ == "__main__":
    main()

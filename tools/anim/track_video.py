"""Шаг 4 пайплайна героев (docs/hero_pipeline.md): видео → суставы на каждом кадре.

Видео может состоять из нескольких синхронных ракурсов, стоящих рядом по горизонтали
(например, «сбоку | спереди»): каждый ракурс трекается отдельно.

Трекер — MediaPipe Pose Landmarker (33 точки на кадр). Окружение (Python 3.12):
  uv venv --python 3.12 .venv-anim && VIRTUAL_ENV=.venv-anim uv pip install mediapipe opencv-python-headless numpy
Модель pose_landmarker_heavy.task — с storage.googleapis.com/mediapipe-models
(pose_landmarker/pose_landmarker_heavy/float16/latest/).

Запуск:
  .venv-anim/bin/python tools/anim/track_video.py --video walk.mp4 --views side,front \
      --model pose_landmarker_heavy.task --out walk_track.json [--overlay overlay_dir]

Результат — JSON: fps, размеры, и для каждого ракурса по кадрам 33 точки
[x, y, видимость] в пикселях этого ракурса (null — человек не найден).
"""
import argparse, json
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np
from mediapipe.tasks.python import BaseOptions
from mediapipe.tasks.python.vision import PoseLandmarker, PoseLandmarkerOptions, RunningMode

# Пары точек для отрисовки скелета на оверлее.
BONES = [(11, 12), (11, 13), (13, 15), (12, 14), (14, 16), (11, 23), (12, 24), (23, 24),
         (23, 25), (25, 27), (27, 29), (29, 31), (27, 31), (24, 26), (26, 28), (28, 30), (30, 32), (28, 32)]


def parse_args():
    parser = argparse.ArgumentParser()
    parser.add_argument("--video", required=True, type=Path)
    parser.add_argument("--views", default="front", help="ракурсы слева направо через запятую")
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--overlay", type=Path, help="папка для кадров с нарисованным скелетом")
    return parser.parse_args()


def landmarker(model):
    options = PoseLandmarkerOptions(
        base_options=BaseOptions(model_asset_path=str(model)),
        running_mode=RunningMode.VIDEO, num_poses=1,
        min_pose_detection_confidence=0.3, min_tracking_confidence=0.3)
    return PoseLandmarker.create_from_options(options)


def main():
    args = parse_args()
    views = args.views.split(",")
    capture = cv2.VideoCapture(str(args.video))
    fps = capture.get(cv2.CAP_PROP_FPS)
    trackers = {view: landmarker(args.model) for view in views}
    result = {"video": args.video.name, "fps": fps, "views": {}}
    if args.overlay:
        args.overlay.mkdir(parents=True, exist_ok=True)
    frame_index = 0
    while True:
        ok, frame = capture.read()
        if not ok:
            break
        height, width = frame.shape[:2]
        view_width = width // len(views)
        drawn = frame.copy()
        for i, view in enumerate(views):
            crop = np.ascontiguousarray(frame[:, i * view_width:(i + 1) * view_width])
            image = mp.Image(image_format=mp.ImageFormat.SRGB, data=cv2.cvtColor(crop, cv2.COLOR_BGR2RGB))
            detection = trackers[view].detect_for_video(image, int(frame_index * 1000 / fps))
            entry = result["views"].setdefault(view, {"width": view_width, "height": height, "frames": []})
            if not detection.pose_landmarks:
                entry["frames"].append(None)
                continue
            points = [[p.x * view_width, p.y * height, p.visibility] for p in detection.pose_landmarks[0]]
            entry["frames"].append([[round(v, 2) for v in point] for point in points])
            if args.overlay:
                for a, b in BONES:
                    pa = (int(points[a][0]) + i * view_width, int(points[a][1]))
                    pb = (int(points[b][0]) + i * view_width, int(points[b][1]))
                    color = (60, 60, 255) if a % 2 == 0 and b % 2 == 0 else (255, 140, 40) if a % 2 and b % 2 else (80, 230, 80)
                    cv2.line(drawn, pa, pb, color, 3)
        if args.overlay:
            cv2.imwrite(str(args.overlay / f"{frame_index:03d}.png"), drawn)
        frame_index += 1
    for view, entry in result["views"].items():
        missing = sum(1 for f in entry["frames"] if f is None)
        print(f"{view}: {len(entry['frames'])} frames, missing {missing}")
    args.out.write_text(json.dumps(result))
    print("WROTE", args.out)


if __name__ == "__main__":
    main()

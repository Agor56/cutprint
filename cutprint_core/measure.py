"""Measure cut timing, visible text, framing and color from sampled frames."""

from __future__ import annotations

import subprocess
from collections.abc import Iterable
from statistics import median

import cv2
import numpy as np
from PIL import Image

from .captions import inspect_caption, summarize_captions
from .media import MediaError, MediaInfo, SAMPLE_FPS

FACE_MODEL = "/usr/share/opencv4/haarcascades/haarcascade_frontalface_default.xml"


def histogram(frame: np.ndarray) -> np.ndarray:
    # HSV bins and Bhattacharyya comparison are adapted from Visual Style Builder.
    hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV)
    hist = cv2.calcHist([hsv], [0, 1, 2], None, [12, 4, 4], [0, 180, 0, 256, 0, 256])
    return cv2.normalize(hist, hist).flatten()


def measure_pacing(
    scores: list[float], frame_changes: list[float], duration: float
) -> tuple[dict, dict]:
    center = median(scores)
    deviation = median(abs(score - center) for score in scores)
    threshold = max(0.32, center + max(0.12, 4.5 * deviation))
    peaks = [
        index for index in range(1, len(scores))
        if scores[index] >= threshold
        and scores[index] == max(scores[max(0, index - 2):index + 3])
        and index / SAMPLE_FPS < duration
    ]
    selected = []
    for index in sorted(peaks, key=lambda candidate: scores[candidate], reverse=True):
        if all(abs(index - peak) >= 3 for peak in selected):
            selected.append(index)

    cut_times = sorted(index / SAMPLE_FPS for index in selected)
    boundaries = [0.0, *cut_times, duration]
    durations = [right - left for left, right in zip(boundaries, boundaries[1:])]
    between_cuts = [
        change for index, change in enumerate(frame_changes)
        if index > 0 and all(abs(index - cut) > 1 for cut in selected)
    ]
    typical_change = median(between_cuts) if between_cuts else None
    pacing = {
        "detected_cuts": len(cut_times),
        "cut_times_seconds": [round(time, 3) for time in cut_times],
        "cuts_per_minute": round(len(cut_times) / duration * 60, 1),
        "median_shot_seconds": round(median(durations), 2),
    }
    motion = {
        "median_frame_change_percent": round(typical_change * 100, 1) if typical_change is not None else None,
        "level": motion_level(typical_change),
    }
    return pacing, motion


def motion_level(change: float | None) -> str:
    if change is None:
        return "unavailable"
    if change < 0.02:
        return "low"
    if change < 0.07:
        return "moderate"
    return "high"


def face_box(frame: np.ndarray, detector: cv2.CascadeClassifier) -> tuple[float, float, float] | None:
    if detector.empty():
        return None
    height, width = frame.shape[:2]
    gray = cv2.equalizeHist(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY))
    minimum = max(20, round(min(width, height) * 0.08))
    faces = detector.detectMultiScale(gray, scaleFactor=1.12, minNeighbors=5, minSize=(minimum, minimum))
    if len(faces) == 0:
        return None
    x, y, face_width, face_height = max(faces, key=lambda box: int(box[2]) * int(box[3]))
    return (x + face_width / 2) / width, (y + face_height / 2) / height, face_height / height


def summarize_framing(faces: list[tuple[float, float, float]], frames_checked: int, available: bool) -> dict:
    if not available:
        return {"status": "unavailable"}
    if not faces:
        return {"status": "not_detected", "frames_checked": frames_checked}
    x, y, face_height = (median(values) for values in zip(*faces))
    position = "left of center" if x < 0.40 else "right of center" if x > 0.60 else "near the center"
    shot_size = "wide" if face_height < 0.16 else "medium" if face_height < 0.30 else "close"
    return {
        "status": "sampled",
        "frames_checked": frames_checked,
        "frames_with_face": len(faces),
        "face_position": position,
        "shot_size_estimate": shot_size,
        "face_center_x_percent": round(x * 100, 1),
        "face_center_y_percent": round(y * 100, 1),
        "face_height_percent": round(face_height * 100, 1),
    }


def summarize_color(tiles: list[np.ndarray]) -> dict:
    # Color quantization by median cut is adapted from Visual Style Builder.
    sample = np.vstack(tiles)
    rgb = cv2.cvtColor(sample, cv2.COLOR_BGR2RGB)
    image = Image.fromarray(rgb).quantize(colors=6, method=Image.Quantize.MEDIANCUT)
    values = image.getpalette()
    palette = []
    for count, index in sorted(image.getcolors(), reverse=True):
        r, g, b = values[index * 3:index * 3 + 3]
        palette.append({"hex": f"#{r:02X}{g:02X}{b:02X}", "share_percent": round(count * 100 / image.width / image.height, 1)})

    lightness = cv2.cvtColor(sample, cv2.COLOR_BGR2LAB)[:, :, 0] * (100 / 255)
    low, mid, high = np.percentile(lightness, [10, 50, 90])
    saturation = float(cv2.cvtColor(sample, cv2.COLOR_BGR2HSV)[:, :, 1].mean() / 255)
    return {
        "palette": palette,
        "lightness_percentiles": {"10": round(float(low), 1), "50": round(float(mid), 1), "90": round(float(high), 1)},
        "brightness": "dark" if mid < 35 else "bright" if mid > 70 else "mid-brightness",
        "contrast": "soft" if high - low < 28 else "strong" if high - low > 64 else "moderate",
        "saturation": "muted" if saturation < 0.23 else "rich" if saturation > 0.48 else "moderate",
        "average_saturation_percent": round(saturation * 100, 1),
    }


def measure(
    frames: Iterable[np.ndarray], info: MediaInfo, seconds: int, language: str
) -> dict:
    cv2.setNumThreads(1)
    detector = cv2.CascadeClassifier(FACE_MODEL)
    faces, captions, tiles = [], [], []
    face_attempts, ocr_attempts, ocr_failures = 0, 0, 0
    scores, frame_changes = [], []
    prev_hist, prev_gray = None, None

    for index, frame in enumerate(frames):
        thumb = cv2.resize(frame, (72, 72), interpolation=cv2.INTER_AREA)
        gray = cv2.cvtColor(thumb, cv2.COLOR_BGR2GRAY)
        hist = histogram(thumb)
        if prev_hist is None:
            scores.append(0.0)
            frame_changes.append(0.0)
        else:
            distance = cv2.compareHist(prev_hist, hist, cv2.HISTCMP_BHATTACHARYYA)
            change = float(cv2.absdiff(prev_gray, gray).mean() / 255)
            scores.append(0.76 * distance + 0.24 * change)
            frame_changes.append(change)
        prev_hist, prev_gray = hist, gray

        if index % 4 == 0:
            tiles.append(cv2.resize(frame, (36, 36), interpolation=cv2.INTER_AREA))
        if index % SAMPLE_FPS == 0 and not detector.empty():
            face_attempts += 1
            if face := face_box(frame, detector):
                faces.append(face)
        if index % 12 == 0 and language != "off":
            ocr_attempts += 1
            try:
                if caption := inspect_caption(frame, language):
                    captions.append(caption)
            except (subprocess.SubprocessError, RuntimeError, ValueError):
                ocr_failures += 1

    if not scores:
        raise MediaError("The video did not return any frames for analysis.")
    duration = min(seconds, len(scores) / SAMPLE_FPS, info.duration or seconds)
    pacing, motion = measure_pacing(scores, frame_changes, duration)
    return {
        "schema_version": 1,
        "tool": "Cutprint",
        "video": {
            "display_width": info.width,
            "display_height": info.height,
            "orientation": "portrait" if info.height > info.width else "landscape" if info.width > info.height else "square",
            "source_seconds": round(info.duration, 3) if info.duration is not None else None,
            "analyzed_seconds": round(duration, 3),
            "sample_fps": SAMPLE_FPS,
            "frames_sampled": len(scores),
        },
        "pacing": pacing,
        "captions": summarize_captions(captions, ocr_attempts, ocr_failures, language),
        "framing": summarize_framing(faces, face_attempts, not detector.empty()),
        "color": summarize_color(tiles),
        "motion": motion,
    }

"""Estimate the appearance of on-screen captions without exporting OCR text."""

from __future__ import annotations

import csv
import io
import subprocess
from collections import Counter, defaultdict
from dataclasses import dataclass
from statistics import median

import cv2
import numpy as np

OCR_LANGUAGES = ("eng", "spa", "heb", "rus")


@dataclass(frozen=True)
class CaptionSample:
    text: str
    words: int
    center_y: float
    height: float
    confidence: float


def inspect_caption(frame: np.ndarray, language: str) -> CaptionSample | None:
    if language == "off":
        return None
    enlarged = cv2.resize(frame, None, fx=1.6, fy=1.6, interpolation=cv2.INTER_CUBIC)
    ok, encoded = cv2.imencode(".png", enlarged)
    if not ok:
        raise RuntimeError("Could not prepare an OCR sample.")
    result = subprocess.run(
        ["tesseract", "stdin", "stdout", "-l", language, "--psm", "11", "tsv"],
        input=encoded.tobytes(),
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=True,
        timeout=6,
    )
    height, width = enlarged.shape[:2]
    lines = defaultdict(list)
    rows = csv.DictReader(
        io.StringIO(result.stdout.decode("utf-8", errors="replace")),
        delimiter="\t",
        quoting=csv.QUOTE_NONE,
    )
    for row in rows:
        text = (row.get("text") or "").strip()
        if row.get("level") != "5" or not any(char.isalnum() for char in text):
            continue
        confidence = float(row["conf"])
        if confidence >= 50:
            line_id = (row["block_num"], row["par_num"], row["line_num"])
            lines[line_id].append((
                text, int(row["left"]), int(row["top"]),
                int(row["width"]), int(row["height"]), confidence,
            ))

    candidates = []
    for words in lines.values():
        left = min(word[1] for word in words)
        right = max(word[1] + word[3] for word in words)
        top = min(word[2] for word in words)
        bottom = max(word[2] + word[4] for word in words)
        center_x = (left + right) / (2 * width)
        center_y = (top + bottom) / (2 * height)
        line_height = (bottom - top) / height
        if not (0.18 <= center_x <= 0.82 and 0.30 <= center_y <= 0.96 and 0.015 <= line_height <= 0.20):
            continue
        text = " ".join(word[0] for word in words)
        confidence = median(word[5] for word in words)
        candidates.append(CaptionSample(text, len(words), center_y, line_height, confidence))

    if not candidates:
        return None
    return max(
        candidates,
        key=lambda sample: sample.confidence / 100 + sample.center_y * 0.3 + min(sample.words, 8) * 0.04,
    )


def text_case(text: str) -> str:
    cased = [char for char in text if char.lower() != char.upper()]
    if not cased:
        return "no letter case"
    if all(char.isupper() for char in cased):
        return "uppercase"
    if all(char.islower() for char in cased):
        return "lowercase"
    return "mixed or sentence case"


def summarize_captions(
    samples: list[CaptionSample], attempts: int, failed: int, language: str
) -> dict:
    if language == "off":
        return {"status": "off"}
    completed = attempts - failed
    result = {
        "status": "unavailable" if completed == 0 else "not_detected",
        "ocr_language": language,
        "frames_checked": completed,
        "frames_with_text": len(samples),
        "ocr_failures": failed,
    }
    if not samples:
        return result

    center_y = median(sample.center_y for sample in samples)
    distinct_text = {sample.text.casefold() for sample in samples}
    result.update({
        "status": "sampled",
        "placement": "near the middle" if center_y < 0.60 else "in the lower third",
        "center_y_percent": round(center_y * 100, 1),
        "line_height_percent": round(median(sample.height for sample in samples) * 100, 1),
        "median_words_per_line": round(median(sample.words for sample in samples), 1),
        "letter_case": Counter(text_case(sample.text) for sample in samples).most_common(1)[0][0],
        "same_text_in_all_detections": len(samples) >= 3 and len(distinct_text) == 1,
    })
    return result

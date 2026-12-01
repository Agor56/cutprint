"""Decode local movie files into a bounded sequence of sample frames."""

from __future__ import annotations

import json
import math
import subprocess
import tempfile
from contextlib import contextmanager
from dataclasses import dataclass
from pathlib import Path
from typing import BinaryIO, Iterator

import numpy as np

SAMPLE_FPS = 8
MAX_SECONDS = 60
MAX_FILE_BYTES = 1024**3
MAX_PIXELS = 36_000_000
SAMPLE_EDGE = 448
INPUT_OPTIONS = (
    "-protocol_whitelist", "file,pipe",
    "-format_whitelist", "mov,matroska,webm",
    "-probesize", "10000000",
    "-analyzeduration", "5000000",
)


class MediaError(Exception):
    """An input cannot be read or decoded within the analysis limits."""


@dataclass(frozen=True)
class MediaInfo:
    width: int
    height: int
    sample_width: int
    sample_height: int
    duration: float | None


def read_video_info(path: Path) -> MediaInfo:
    if not path.is_file():
        raise MediaError("Choose a regular video file.")
    if path.stat().st_size > MAX_FILE_BYTES:
        raise MediaError("The video exceeds the 1 GiB input limit.")

    command = [
        "ffprobe", "-v", "error", *INPUT_OPTIONS, "-select_streams", "V:0",
        "-show_entries",
        "stream=width,height,sample_aspect_ratio,duration:stream_side_data=rotation:format=duration",
        "-of", "json", "-i", str(path),
    ]
    try:
        result = subprocess.run(command, capture_output=True, check=True, timeout=20)
        info = json.loads(result.stdout)
        stream = info["streams"][0]
        width, height = int(stream["width"]), int(stream["height"])
    except subprocess.TimeoutExpired as error:
        raise MediaError("Reading the video metadata took too long.") from error
    except (IndexError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        raise MediaError("Could not read a video track. Use MP4, MOV, MKV or WebM.") from error

    if not 0 < width * height <= MAX_PIXELS or min(width, height) < 2:
        raise MediaError("The video frame size is outside the supported range.")

    if ratio := stream.get("sample_aspect_ratio"):
        left, right = (ratio.split(":") + ["0"])[:2]
        if left.isdecimal() and right.isdecimal() and int(left) and int(right):
            width = max(1, round(width * int(left) / int(right)))
    for side_data in stream.get("side_data_list", []):
        if side_data.get("rotation") in (-270, -90, 90, 270):
            width, height = height, width
            break

    scale = SAMPLE_EDGE / max(width, height)
    sample_width = max(2, 2 * round(width * scale / 2))
    sample_height = max(2, 2 * round(height * scale / 2))
    return MediaInfo(width, height, sample_width, sample_height, positive_duration(info, stream))


def positive_duration(info: dict, stream: dict) -> float | None:
    for value in (stream.get("duration"), info.get("format", {}).get("duration")):
        try:
            duration = float(value)
        except (TypeError, ValueError):
            continue
        if math.isfinite(duration) and duration > 0:
            return duration
    return None


@contextmanager
def decoded_samples(path: Path, info: MediaInfo, seconds: int) -> Iterator[BinaryIO]:
    # A bounded temporary file lets subprocess.run enforce a decoder deadline.
    # The disposable container holds this file in its size-limited /tmp mount.
    with tempfile.TemporaryFile() as frames:
        filters = (
            f"fps={SAMPLE_FPS}:start_time=0:eof_action=pass,"
            f"scale={info.sample_width}:{info.sample_height}:flags=area,setsar=1"
        )
        command = [
            "ffmpeg", "-nostdin", "-v", "error", "-filter_threads", "1",
            *INPUT_OPTIONS, "-max_pixels", str(MAX_PIXELS), "-threads", "2",
            "-i", str(path), "-map", "0:V:0", "-an", "-sn", "-dn",
            "-vf", filters, "-t", str(seconds), "-frames:v", str(seconds * SAMPLE_FPS),
            "-c:v", "rawvideo", "-threads", "1", "-f", "rawvideo", "-pix_fmt", "bgr24", "pipe:1",
        ]
        try:
            subprocess.run(command, stdout=frames, stderr=subprocess.DEVNULL, check=True, timeout=120)
        except subprocess.TimeoutExpired as error:
            raise MediaError("Decoding the video exceeded the two-minute limit.") from error
        except subprocess.CalledProcessError as error:
            raise MediaError("Could not decode the video. Try a standard H.264 MP4 file.") from error

        if not frames.tell():
            raise MediaError("The video did not contain enough decodable frames.")
        frames.seek(0)
        yield frames


def iter_frames(decoded: BinaryIO, info: MediaInfo) -> Iterator[np.ndarray]:
    shape = (info.sample_height, info.sample_width, 3)
    frame_bytes = math.prod(shape)
    while data := decoded.read(frame_bytes):
        if len(data) != frame_bytes:
            raise MediaError("The decoder returned an incomplete frame.")
        yield np.frombuffer(data, dtype=np.uint8).reshape(shape)

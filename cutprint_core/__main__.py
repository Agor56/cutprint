"""Command-line entry point for Cutprint."""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from .captions import OCR_LANGUAGES
from .measure import measure
from .media import MAX_SECONDS, MediaError, decoded_samples, iter_frames, read_video_info
from .report import write_guides


def main() -> int:
    parser = argparse.ArgumentParser(
        prog="cutprint",
        description="Measure a local video's editing style and export Markdown and JSON.",
    )
    parser.add_argument("video", type=Path, help="MP4, MOV, MKV or WebM video file")
    parser.add_argument("output", type=Path, help="empty directory for the guide")
    parser.add_argument(
        "--seconds", type=int, default=MAX_SECONDS, metavar="1–60",
        help=f"analyze up to this many seconds (default {MAX_SECONDS})",
    )
    parser.add_argument(
        "--ocr-lang", choices=(*OCR_LANGUAGES, "off"), default="eng",
        help="caption language, or off to skip OCR (default eng)",
    )
    args = parser.parse_args()
    if not 1 <= args.seconds <= MAX_SECONDS:
        parser.error(f"--seconds must be between 1 and {MAX_SECONDS}.")

    try:
        if not args.output.is_dir() or any(args.output.iterdir()):
            raise MediaError("Choose an empty output directory.")
        info = read_video_info(args.video)
        print(f"Analyzing up to {args.seconds} seconds of video.", flush=True)
        with decoded_samples(args.video, info, args.seconds) as samples:
            guide = measure(iter_frames(samples, info), info, args.seconds, args.ocr_lang)
        write_guides(args.output, guide)
    except (MediaError, OSError) as error:
        print(f"Cutprint could not finish. {error}", file=sys.stderr)
        return 1
    print("Saved style-guide.md and style-guide.json.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

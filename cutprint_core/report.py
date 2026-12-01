"""Turn measurements into a style guide an editor can use."""

from __future__ import annotations

import json
from pathlib import Path


def render_markdown(guide: dict) -> str:
    video = guide["video"]
    pacing = guide["pacing"]
    text = guide["captions"]
    framing = guide["framing"]
    color = guide["color"]
    motion = guide["motion"]
    lines = [
        "# Cutprint style guide",
        "",
        f"Analyzed {video['analyzed_seconds']:g} seconds of {video['orientation']} video "
        f"at {video['display_width']} × {video['display_height']}.",
        "",
        "## Cut timing",
        "",
    ]
    if pacing["detected_cuts"]:
        times = ", ".join(f"{time:g}s" for time in pacing["cut_times_seconds"])
        lines += [
            f"- {pacing['detected_cuts']} likely hard cuts at {times}.",
            f"- The typical shot lasted {pacing['median_shot_seconds']:g}s "
            f"({pacing['cuts_per_minute']:g} cuts per minute in the sample).",
            f"- To match the pace, start with shots around {pacing['median_shot_seconds']:g}s.",
        ]
    else:
        lines.append("- Cutprint found no clear hard cuts. Start with a continuous shot for this look.")

    lines += ["", "## Captions", ""]
    if text["status"] == "sampled":
        lines += [
            f"- Caption-like text appeared in {text['frames_with_text']} of {text['frames_checked']} checked frames.",
            f"- Place a line {text['placement']}, centered about {text['center_y_percent']:g}% down "
            f"the frame. Use a visible line height of about {text['line_height_percent']:g}% of the frame.",
            f"- Aim for about {text['median_words_per_line']:g} words per line.",
        ]
        if text["letter_case"] != "no letter case":
            lines.append(f"- Match the reference's {text['letter_case']} lettering.")
        if text["same_text_in_all_detections"]:
            lines.append("- The same text appeared in every detection. It may be a persistent title.")
    elif text["status"] == "off":
        lines.append("- Caption analysis was turned off.")
    elif text["status"] == "unavailable":
        lines.append("- OCR could not return usable checks for this run.")
    else:
        lines.append(f"- Cutprint found no caption-like text in {text['frames_checked']} checked frames.")

    lines += ["", "## Framing", ""]
    if framing["status"] == "sampled":
        lines += [
            f"- A face was detected in {framing['frames_with_face']} of {framing['frames_checked']} checked frames.",
            f"- Frame for a {framing['shot_size_estimate']} shot. Place the main face {framing['face_position']} "
            f"at about {framing['face_center_y_percent']:g}% of the way down the frame.",
            f"- The main face took up about {framing['face_height_percent']:g}% of the frame height.",
        ]
    elif framing["status"] == "unavailable":
        lines.append("- Face detection was unavailable.")
    else:
        lines.append(f"- Cutprint found no clear frontal face in {framing['frames_checked']} checked frames.")

    lines += [
        "", "## Color", "",
        f"- Start with a {color['brightness']} image, {color['contrast']} contrast "
        f"and {color['saturation']} saturation.",
        "- Most common colors (estimated share of sampled pixels).",
    ]
    lines.extend(f"  - `{item['hex']}` · {item['share_percent']:g}%" for item in color["palette"])

    lines += ["", "## Motion", ""]
    if motion["level"] == "unavailable":
        lines.append("- There were too few frames between cuts for a motion estimate.")
    else:
        lines.append(
            f"- Between-cut frame change was {motion['level']} "
            f"(median {motion['median_frame_change_percent']:g}% brightness change between samples)."
        )
    lines += [
        "",
        "These are estimates from sampled frames. Use the guide to match the editing style "
        "with your own footage.",
        "",
    ]
    return "\n".join(lines)


def write_guides(directory: Path, guide: dict) -> None:
    documents = {
        "style-guide.md": render_markdown(guide),
        "style-guide.json": json.dumps(guide, indent=2, ensure_ascii=False, allow_nan=False) + "\n",
    }
    created = []
    try:
        for name, contents in documents.items():
            destination = directory / name
            with destination.open("x", encoding="utf-8") as output:
                created.append(destination)
                output.write(contents)
    except OSError:
        for destination in created:
            destination.unlink(missing_ok=True)
        raise

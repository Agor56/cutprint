FROM debian:trixie-slim AS dependencies

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ffmpeg opencv-data python3 python3-numpy python3-opencv python3-pil \
        tesseract-ocr tesseract-ocr-eng tesseract-ocr-spa tesseract-ocr-heb tesseract-ocr-rus \
    && rm -rf /var/lib/apt/lists/*

FROM dependencies

ENV HOME=/tmp \
    OMP_THREAD_LIMIT=1 \
    OPENBLAS_NUM_THREADS=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONNOUSERSITE=1

WORKDIR /opt/cutprint
COPY cutprint_core/ ./cutprint_core/
RUN mkdir -p /input /output && touch /input/video
USER 65532:65532
ENTRYPOINT ["python3", "-m", "cutprint_core"]

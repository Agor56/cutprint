<p align="center">
  <img src="docs/assets/cutprint-icon.png" alt="Cutprint app icon" width="96" height="96">
</p>

<h1 align="center">Cutprint</h1>

Turn a video file into a short guide for editing your own footage in the same style. Cutprint measures hard cuts, caption placement and line size, face framing, color, and how much the image moves between cuts.

![Cutprint on macOS showing a completed style guide, its color palette, and the analysis settings](docs/assets/cutprint-macos.png)

## Run on your Mac

The Mac app requires macOS 14 or later and Docker Desktop. Building from source also requires Apple's Command Line Tools with Swift 6. Run **xcode-select --install** if you need those tools, then build the app from the project folder.

~~~sh
./build-app
~~~

Start Docker Desktop and double-click **Cutprint.app** in the project folder. Drop a video onto the window or click **Choose video**, then click **Analyze video**. When analysis finishes, **View guide** opens the editing notes and **Show files** reveals both exports in Finder.

Cutprint saves guides to the **Guides** folder in this project by default. Use **Save guides to** in the app to choose a different location. Each analysis gets its own subfolder.

On the first run, click **Build analysis image** when prompted, then retry your video. The image build downloads the tools and caption language packs once.

## Run from Terminal

With Docker Desktop running, build the image if it hasn’t been built yet.

~~~sh
./cutprint --build
~~~

Give Cutprint a video and a new or empty folder for its results.

~~~sh
./cutprint "$HOME/Downloads/reference.mp4" "$HOME/Downloads/reference-guide"
~~~

Open **style-guide.md** for editing notes or **style-guide.json** for the measurements. Cutprint accepts MP4, MOV, MKV, and WebM files up to 1 GiB. It samples the first minute by default. Add **--seconds 20** to analyze a shorter opening.

Caption analysis defaults to English. Choose Spanish, Hebrew, or Russian in the Mac app, or pass **--ocr-lang spa**, **--ocr-lang heb**, or **--ocr-lang rus** in Terminal. To skip captions, turn off **Read captions** in the app or use **--ocr-lang off** in Terminal.

## What the guide measures

- **Cuts** include likely hard-cut timestamps, cuts per minute, and typical shot length.
- **Captions** include position, line height, typical word count, and letter case. The exported files omit recognized words from the video.
- **Framing** uses the largest frontal face detected in sampled frames. Profiles, very small faces, and stylized footage can give sparse results.
- **Color and motion** include dominant colors, contrast, saturation, and estimates from changes between adjacent frames.

The guide is an editing reference. Gradual transitions, logos, and unusual layouts can affect the estimates.

## How it runs

The image build downloads standard Debian packages, including FFmpeg, OpenCV, and Tesseract with its language data. Every analysis runs in a fresh container without network access. The container receives one read-only video file and the output folder. It runs without elevated privileges and has CPU, memory, and process limits.

## License

Cutprint is available under the MIT License. Shot and palette measurements include adaptations from Visual Style Builder. [Cutprint license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [Visual Style Builder](https://github.com/KallawayContent/visual-style-builder)

#!/usr/bin/env python3
"""Bounded GFX-004 experiment. Never downloads proprietary weights or a DLL."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import statistics
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRATCH = ROOT / ".scratch/gfx-004"
VENDOR = ROOT / ".scratch/vendor/MLX-DLSS"
REVISION = "e6e030caabe5f023bf367dd8328718f7ef8fcf3e"
CASES = ("interior", "exterior", "avatar")


def command(*args: str, cwd: Path = ROOT) -> str:
    return subprocess.check_output(args, cwd=cwd, text=True).strip()


def digest(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            hasher.update(block)
    return hasher.hexdigest()


def save_json(path: Path, data: object) -> None:
    path.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")


def prepare() -> None:
    if not VENDOR.exists():
        VENDOR.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["git", "clone", "https://github.com/iamwavecut/MLX-DLSS", str(VENDOR)], check=True)
        subprocess.run(["git", "-C", str(VENDOR), "checkout", "--detach", REVISION], check=True)
    if command("git", "rev-parse", "HEAD", cwd=VENDOR) != REVISION:
        raise ValueError("Vendor revision differs; preserve it and use a separate clean scratch checkout")
    if command("git", "status", "--porcelain", cwd=VENDOR):
        raise ValueError("Vendor checkout has edits; preserve them")
    runtime = SCRATCH / "runtime"
    (runtime / "Sources").mkdir(parents=True, exist_ok=True)
    shutil.copyfile(Path(__file__).with_name("Package.swift"), runtime / "Package.swift")
    shutil.copyfile(Path(__file__).with_name("Package.resolved"), runtime / "Package.resolved")
    shutil.copyfile(Path(__file__).with_name("Benchmark.swift"), runtime / "Sources/Benchmark.swift")
    save_json(SCRATCH / "source-provenance.json", {
        "aurora_base": command("git", "rev-parse", "HEAD"),
        "branch": command("git", "branch", "--show-current"),
        "mlx_dlss_revision": REVISION,
        "mlx_dlss_source_license": "Apache-2.0; does not license NVIDIA models",
        "model": None, "inference_executed": False,
        "harness_sha256": {p.name: digest(p) for p in Path(__file__).parent.iterdir() if p.is_file()},
    })
    print(f"Prepared {runtime.relative_to(ROOT)}; no model downloaded")


def binary() -> Path:
    runtime = SCRATCH / "runtime"
    bindir = Path(command("swift", "build", "--package-path", str(runtime), "-c", "release", "--show-bin-path"))
    return bindir / "gfx004"


def capture(case: str) -> None:
    """Use the task-owned dev binary and documented launch-only demo options."""
    from PIL import Image

    viewer = ROOT / "target/debug/aurora-viewer"
    if not viewer.is_file():
        raise ValueError("Build the task-owned dev viewer with its normal build gate first")
    folder = SCRATCH / "capture" / case
    fixture = SCRATCH / "fixtures" / f"{case}.png"
    if folder.exists() or fixture.exists():
        raise ValueError("Capture already exists; preserve it before choosing a new run")
    folder.mkdir(parents=True)
    fixture.parent.mkdir(parents=True, exist_ok=True)
    # Do not inherit unrelated AURORA_* experiments. No shared Preferences are written.
    environment = {k: v for k, v in os.environ.items() if not k.startswith("AURORA_")}
    options = {
        "AURORA_DEMO": "1", "AURORA_WINDOW_SIZE": "1280,800", "AURORA_GRAPHICS_PRESET": "high",
        "AURORA_DEMO_GFX004": "1",
        "AURORA_FPS_LIMIT": "60", "AURORA_DEMO_SNAPSHOT_FRAME": "720",
        "AURORA_PROFILE": "1", "AURORA_RENDER_SCALE": "100", "AURORA_AA": "6",
        "AURORA_MAX_COMPLEXITY": "0", "AURORA_TEXTURE_BUDGET_MB": "2048",
        "AURORA_DEMO_CAM": "0,0.1,5",
        "AURORA_DEMO_SNAPSHOT": f"save:512x320:png:{folder}",
        "AURORA_CAPTURE": str(folder / "screen.png"), "AURORA_CAPTURE_FRAMES": "1100",
        "AURORA_CAPTURE_EXIT": "1",
    }
    options.update({
        "interior": {"AURORA_DEMO_BOUNCE": "1", "AURORA_DEMO_POS": "131.5,134.5",
                     "AURORA_DEMO_CAMERA": "close,530,420,35"},
        "exterior": {"AURORA_DEMO_PBR_METAL": "1", "AURORA_DEMO_TOD": "2",
                     "AURORA_DEMO_CAMERA": "close,570,400,20"},
        "avatar": {"AURORA_DEMO_CLASSIC": "1", "AURORA_DEMO_HAIR_CARDS": "24",
                   "AURORA_DEMO_CAM": "0,0.1,5",
                   "AURORA_DEMO_CAMERA": "close,640,500,45",
                   "AURORA_DEMO_PHOTO_GAZE": "turn"},
    }[case])
    environment.update(options)
    environment["RUST_LOG"] = "info"
    with (folder / "stdout.log").open("w") as log:
        subprocess.run([
            str(viewer), "--title", f"Test gfx-004-{case} [AUTOMATION - DO NOT TOUCH]",
        ], cwd=ROOT, env=environment, stdout=log, stderr=subprocess.STDOUT, check=True, timeout=240)
    photos = [p for p in folder.glob("*.png") if p.name != "screen.png"]
    if len(photos) != 1:
        raise ValueError(f"Expected one actual Aurora photo; found {len(photos)}. Inspect capture log")
    with Image.open(photos[0]) as image:
        if image.size != (512, 320):
            raise ValueError("Aurora snapshot dimensions differ; no silent resizing")
    shutil.copyfile(photos[0], fixture)
    # Keep the reproducible launch options without absolute machine-specific paths.
    options["AURORA_CAPTURE"] = f".scratch/gfx-004/capture/{case}/screen.png"
    options["AURORA_DEMO_SNAPSHOT"] = f"save:512x320:png:.scratch/gfx-004/capture/{case}"
    save_json(folder / "capture.json", {
        "case": case, "viewer_source_commit": command("git", "rev-parse", "HEAD"),
        "viewer_binary_sha256": digest(viewer),
        "fixture_override_source_sha256": digest(ROOT / "crates/aurora-viewer/src/app.rs"),
        "options": options, "fixture_sha256": digest(fixture),
        "provenance": "Aurora offline demo synthetic geometry/bakes; no grid or user assets",
    })
    print(f"Captured {case}: {fixture.relative_to(ROOT)}")


def probe() -> None:
    result = command(str(binary()), "--probe")
    save_json(SCRATCH / "runtime-probe.json", json.loads(result))
    print(result)


def image_controls() -> None:
    from PIL import Image, ImageChops

    fixtures = SCRATCH / "fixtures"
    output = SCRATCH / "image-io-controls"
    subprocess.run([str(binary()), "--image-controls", str(fixtures), str(output)], check=True)
    controls = {}
    for name in CASES:
        original = Image.open(fixtures / f"{name}.png").convert("RGB")
        roundtrip = Image.open(output / f"{name}.png").convert("RGB")
        controls[name] = ImageChops.difference(original, roundtrip).getbbox() is None
    save_json(output / "rgb-byte-exact.json", controls)
    if not all(controls.values()):
        raise ValueError("Image I/O control changed RGB bytes; inspect before model inference")
    print(json.dumps(controls))


def run(model: Path, run_name: str) -> None:
    if Path(run_name).name != run_name or run_name in (".", ".."):
        raise ValueError("Run name must be one directory name")
    manifest_path = model / "manifest.json"
    if not manifest_path.is_file():
        raise ValueError("Missing manifest.json: provide a permitted NeuralRendering-Small.dlssmodel package")
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("architecture") not in (
        "mlxdlss.neural-rendering-transformer.v1", "nrk.neural-rendering-transformer.v1"
    ):
        raise ValueError("A neural-rendering transformer is required; no synthetic/mock fallback")
    # Hash every supplied model file, but keep all filenames/weights in ignored scratch.
    files = {str(p.relative_to(model)): digest(p) for p in sorted(model.rglob("*")) if p.is_file()}
    fixtures = SCRATCH / "fixtures"
    fixture_hashes = {name: digest(fixtures / f"{name}.png") for name in CASES}
    output = SCRATCH / "runs" / run_name
    if output.exists():
        raise ValueError("Run directory exists; choose a new name to preserve evidence")
    output.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([str(binary()), str(model.resolve()), str(fixtures), str(output)], check=True)
    save_json(output / "provenance.json", {
        "mlx_dlss_revision": REVISION, "model_files_sha256": files,
        "fixture_sha256": fixture_hashes, "source": json.loads((SCRATCH / "source-provenance.json").read_text()),
    })
    compare(output)


def compare(output: Path) -> None:
    from PIL import Image, ImageChops, ImageDraw, ImageStat

    timings = json.loads((output / "timings.json").read_text())
    if timings.get("status") != "completed-real-model-inference":
        raise ValueError("Actual model run must complete before creating comparison views")
    reports = []
    for name in CASES:
        original = Image.open(SCRATCH / "fixtures" / f"{name}.png").convert("RGB")
        result = Image.open(output / f"{name}.png").convert("RGB")
        first = Image.open(output / f"{name}-first.png").convert("RGB")
        bypass = Image.open(output / f"{name}-bypass.png").convert("RGB")
        if any(im.size != (512, 320) for im in (original, result, first, bypass)):
            raise ValueError("Comparison requires identical 512x320 images")
        delta = ImageChops.difference(original, result)
        amplified = delta.point(lambda x: min(x * 4, 255))
        delta.save(output / f"{name}-difference.png")
        amplified.save(output / f"{name}-difference-x4.png")
        panel = Image.new("RGB", (1536, 352), (18, 20, 28))
        draw = ImageDraw.Draw(panel)
        for index, (label, im) in enumerate((("Original", original), ("MLX-DLSS / standard / 1x", result), ("Absolute difference x4 (clipped)", amplified))):
            draw.text((512 * index + 10, 9), label, fill=(240, 240, 245))
            panel.paste(im, (512 * index, 32))
        panel.save(output / f"{name}-comparison.png")
        stats = ImageStat.Stat(delta)
        max_channel_delta = ImageChops.lighter(ImageChops.lighter(*delta.split()[:2]), delta.split()[2])
        reports.append({
            "case": name, "mean_absolute_rgb_delta_8bit": statistics.mean(stats.mean),
            "rmse_rgb_delta_8bit": (statistics.mean(v * v for v in stats.rms)) ** 0.5,
            "changed_fraction": 1 - max_channel_delta.histogram()[0] / (512 * 320),
            "bypass_exact": ImageChops.difference(original, bypass).getbbox() is None,
            "repeated_still_exact": ImageChops.difference(first, result).getbbox() is None,
        })
    save_json(output / "image-controls.json", reports)
    if not all(case["bypass_exact"] for case in reports):
        raise ValueError("Bypass control failed: inspect colour conversion before assessing model changes")
    print(json.dumps(reports, indent=2))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("prepare")
    sub.add_parser("probe")
    sub.add_parser("image-controls")
    capture_parser = sub.add_parser("capture")
    capture_parser.add_argument("case", choices=CASES)
    run_parser = sub.add_parser("run")
    run_parser.add_argument("--model", required=True, type=Path)
    run_parser.add_argument("--run-name", required=True)
    compare_parser = sub.add_parser("compare")
    compare_parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        if args.action == "prepare":
            prepare()
        elif args.action == "capture":
            capture(args.case)
        elif args.action == "probe":
            probe()
        elif args.action == "image-controls":
            image_controls()
        elif args.action == "run":
            run(args.model, args.run_name)
        else:
            compare(args.output)
    except (ValueError, OSError, subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
        parser.exit(1, f"GFX-004: {error}\n")


if __name__ == "__main__":
    main()

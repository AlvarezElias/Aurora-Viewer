"""Compare a public InstructPix2Pix checkpoint on the three GFX-004 fixtures (macOS)."""

import argparse
import json
import platform
import resource
import statistics
from importlib.metadata import version
from pathlib import Path
from time import perf_counter

import torch
from diffusers import EulerAncestralDiscreteScheduler, StableDiffusionInstructPix2PixPipeline
from PIL import Image, ImageChops

from experiment import digest, save_json

REVISION = "31519b5cb02a7fd89b906d88731cd4d6a7bbf88d"
PROMPT = "Make this game render look like a realistic photograph with natural light and realistic materials. Keep the same scene, shapes, colors and identity."
SEED = 1371


def memory():
    return {
        "process_peak_rss_bytes": resource.getrusage(resource.RUSAGE_SELF).ru_maxrss,
        "mps_driver_allocated_bytes": torch.mps.driver_allocated_memory(),
        "mps_tensor_allocated_bytes": torch.mps.current_allocated_memory(),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--fixtures", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if not torch.backends.mps.is_available():
        parser.error("The experiment requires an available Metal device")
    args.output.mkdir(parents=True, exist_ok=False)
    manifest = json.loads((args.fixtures / "manifest.json").read_text())
    report = {
        "model": "timbrooks/instruct-pix2pix",
        "expected_revision": REVISION,
        "model_sha256": {
            str(p.relative_to(args.model)): digest(p)
            for p in sorted(args.model.rglob("*"))
            if p.is_file() and ".cache" not in p.relative_to(args.model).parts
        },
        "system": platform.platform(),
        "packages": {p: version(p) for p in ("torch", "torchvision", "diffusers", "transformers", "accelerate", "safetensors", "pillow")},
        "prompt": PROMPT,
        "seed": SEED,
        "steps": 20,
        "text_guidance": 7.5,
        "image_guidance": 1.5,
        "cases": {},
    }
    start = perf_counter()
    pipe = StableDiffusionInstructPix2PixPipeline.from_pretrained(
        args.model, local_files_only=True, variant="fp16", use_safetensors=True, torch_dtype=torch.float16
    ).to("mps")
    pipe.scheduler = EulerAncestralDiscreteScheduler.from_config(pipe.scheduler.config)
    pipe.set_progress_bar_config(disable=True)
    torch.mps.synchronize()
    report["load_seconds"] = perf_counter() - start
    report["after_load"] = memory()
    for fixture in manifest:
        case = fixture["case"]
        path = args.fixtures / (case + ".png")
        if digest(path) != fixture["sha256"]:
            raise ValueError(f"Fixture hash mismatch for {case}")
        src = Image.open(path).convert("RGB")
        times = []
        for trial in range(4):
            generator = torch.Generator(device="cpu").manual_seed(SEED)
            start = perf_counter()
            with torch.inference_mode():
                result = pipe(
                    PROMPT, image=src, num_inference_steps=report["steps"],
                    guidance_scale=report["text_guidance"], image_guidance_scale=report["image_guidance"],
                    generator=generator,
                )
            torch.mps.synchronize()
            times.append(perf_counter() - start)
            if result.nsfw_content_detected != [False]:
                report["cases"][case] = {
                    "status": "safety_checker_withheld_output",
                    "input_sha256": fixture["sha256"],
                    "completed_call_seconds": times,
                    "after_case": memory(),
                }
                save_json(args.output / "measurements.json", report)
                print(f"{case}: output withheld by the model safety checker", flush=True)
                break
            image = result.images[0]
            if image.size != src.size or list(src.size) != fixture["size"]:
                raise ValueError(f"Unexpected dimensions for {case}")
            if trial == 0:
                first = image
                first.save(args.output / (case + ".png"))
        if case in report["cases"]:
            continue
        diff = ImageChops.difference(src, first)
        panel = Image.new("RGB", (src.width * 3, src.height))
        for col, item in enumerate((src, first, diff.point(lambda v: min(255, v * 4)))):
            panel.paste(item, (col * src.width, 0))
        panel.save(args.output / (case + "-comparison.png"))
        report["cases"][case] = {
            "status": "reviewable", "input_sha256": fixture["sha256"], "output_sha256": digest(args.output / (case + ".png")),
            "first_seconds": times[0], "warm_seconds": times[1:],
            "warm_median_seconds": statistics.median(times[1:]), "after_case": memory(),
            "repeat_max_difference_u8": max(high for _, high in ImageChops.difference(first, image).getextrema()),
        }
        save_json(args.output / "measurements.json", report)
        print(case, report["cases"][case]["warm_median_seconds"], flush=True)


if __name__ == "__main__":
    main()

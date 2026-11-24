"""Opt-in numerical and frame-metadata regression checks for the installed GPU backend."""

import json
import os
from pathlib import Path
import sys
from unittest.mock import patch

import numpy as np
import vapoursynth as vs


def main():
    root = Path(__file__).resolve().parents[1] / "jellyfin-mpv-shim-portable"
    sys.path.insert(0, str(root / "config/mpv"))
    os.environ["RIFE_ALLOW_INLINE_TRT_BUILD"] = "1"
    from rife_backend import profile
    from rife_vpy_common import run_rife_profile
    from vs_gpu_helpers import krig_chroma_available

    assert krig_chroma_available(), "Prebuilt Krig extension is not available"
    core = vs.core
    results = []
    cases = [
        ("420-limited", vs.YUV420P10, 1280, 720, 1, 1, False),
        ("422-limited", vs.YUV422P10, 1280, 720, 1, 1, False),
        ("444-full", vs.YUV444P10, 1280, 720, 1, 0, False),
        ("hdr10", vs.YUV420P10, 1280, 720, 9, 1, False),
        ("420-downsample", vs.YUV420P10, 3840, 2160, 1, 1, True),
        ("422-downsample", vs.YUV422P10, 3840, 2160, 1, 1, True),
        ("444-downsample", vs.YUV444P10, 3840, 2160, 1, 0, True),
        ("cpu-fallback", vs.YUV420P10, 1280, 720, 1, 1, False),
        ("cpu-fallback-full", vs.YUV444P10, 1280, 720, 1, 0, False),
        ("cpu-fallback-hdr10", vs.YUV420P10, 1280, 720, 9, 1, False),
    ]
    for name, fmt, width, height, matrix, color_range, downsample in cases:
        first = core.std.BlankClip(width=width, height=height, format=fmt,
                                   length=1, fpsnum=24, fpsden=1, color=[400, 400, 600])
        second = core.std.BlankClip(first, color=[520, 400, 600])
        range_value = vs.Range.RANGE_FULL if color_range == 0 else vs.Range.RANGE_LIMITED
        source = core.std.SetFrameProps((first + second) * 4, _Matrix=matrix,
                                       _Range=int(range_value), _Primaries=9 if matrix == 9 else 1,
                                       _Transfer=16 if matrix == 9 else 1)
        if name.startswith("cpu-fallback"):
            with patch("vs_gpu_helpers.rife_yuv", side_effect=RuntimeError("forced fallback test")):
                output = run_rife_profile(source, factor_num=4, downsample_1080=downsample)
        else:
            output = run_rife_profile(source, factor_num=4, downsample_1080=downsample, strict=True)
        assert output.fps == source.fps * 4, (name, output.fps)
        assert (output.width, output.height) == ((1920, 1080) if downsample else (width, height))
        luma = []
        chroma = []
        for i in range(8):
            frame = output.get_frame(i)
            for prop in ("_Matrix", "_Range", "_Primaries", "_Transfer"):
                assert frame.props[prop] == source.get_frame(0).props[prop], (name, prop, dict(frame.props))
            for plane in frame:
                values = np.asarray(plane)
                assert np.isfinite(values).all() and values.min() >= 0 and values.max() <= 1023, name
            luma.append(float(np.asarray(frame[0]).mean()))
            if i in (0, 4):
                means = [float(np.asarray(frame[p]).mean()) for p in (1, 2)]
                assert abs(means[0] - 400) < 3 and abs(means[1] - 600) < 3, (name, means)
                chroma.append(means)
        assert abs(luma[0] - 400) < 3 and abs(luma[4] - 520) < 3, (name, luma)
        assert all(380 < value < 540 for value in luma[1:4]), (name, luma)
        result = dict(case=name, format=output.format.name, fps=str(output.fps), luma=luma, chroma=chroma)
        results.append(result)
        print(json.dumps(result), flush=True)
    print(json.dumps({"backend": profile()["backend"], "passed": len(results)}), flush=True)


if __name__ == "__main__":
    main()

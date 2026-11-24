"""Opt-in CUDA equivalence check for the installed warpvec1 normalization patch."""

import inspect
import json

import torch
import torch.nn.functional as F
from vsrife.warplayer import warp


def reference(image, flow, divisor, grid):
    dtype = image.dtype
    image = image.to(torch.float)
    flow = flow.to(torch.float)
    flow = torch.cat([flow[:, 0:1] / divisor[0], flow[:, 1:2] / divisor[1]], 1)
    grid = (grid + flow).permute(0, 2, 3, 1)
    return F.grid_sample(image, grid, mode="bilinear", padding_mode="border", align_corners=True).to(dtype)


def main():
    assert "tenFlow / tenFlow_div.view(1, 2, 1, 1)" in inspect.getsource(warp)
    generator = torch.Generator(device="cuda").manual_seed(20261124)
    count = 0
    for width, height in ((64, 64), (1280, 768), (1920, 1088), (3840, 2176)):
        yy, xx = torch.meshgrid(torch.linspace(-1, 1, height, device="cuda"),
                               torch.linspace(-1, 1, width, device="cuda"), indexing="ij")
        grid = torch.stack((xx, yy), 0).unsqueeze(0)
        divisor = torch.tensor([(width - 1) / 2, (height - 1) / 2], device="cuda")
        for dtype in (torch.float16, torch.float32):
            for scale in (4, width * 2):
                image = torch.rand((1, 3, height, width), generator=generator, device="cuda", dtype=dtype)
                flow = torch.randn((1, 2, height, width), generator=generator, device="cuda", dtype=dtype) * scale
                expected = reference(image, flow, divisor, grid)
                actual = warp(image, flow, divisor, grid)
                assert torch.isfinite(actual).all()
                assert torch.equal(actual, expected), (width, height, dtype, scale,
                                                        (actual - expected).abs().max().item())
                print(json.dumps(dict(width=width, height=height, dtype=str(dtype),
                                      out_of_bounds=scale != 4, max_error=0)), flush=True)
                count += 1
                del image, flow, expected, actual
    print(json.dumps({"warpvec1_cases_passed": count}), flush=True)


if __name__ == "__main__":
    main()

"""Opt-in Windows GPU playback regression test; run with portable Python."""

import argparse
import json
import os
from pathlib import Path
import subprocess
import time
from multiprocessing.connection import Client
from uuid import uuid4


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("sample", type=Path)
    parser.add_argument("--startup-timeout", type=float, default=120)
    parser.add_argument("--seconds", type=float, default=5)
    parser.add_argument("--switches", type=int, default=0)
    parser.add_argument("--no-rife", action="store_true")
    parser.add_argument("--expect-rtx-hdr", action="store_true")
    parser.add_argument("--expect-hdr-output", choices=("pq", "scrgb"))
    parser.add_argument("--expect-no-rife", action="store_true")
    parser.add_argument("--wait-rife-timeout", type=float, default=0)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    portable = root / "jellyfin-mpv-shim-portable"
    config = portable / "config/mpv"
    logs = portable / "config/logs"
    name = "smoke-" + uuid4().hex
    log = logs / (name + ".log")
    screenshot = logs / (name + ".png")
    profile = json.loads((config / "rife-backend.json").read_text("utf-8"))
    env = os.environ.copy()
    python = portable / "python"
    site = python / "Lib/site-packages"
    env.update(PYTHONHOME=str(python), PYTHONPATH=str(site), PYTHONUTF8="1",
               PYTHONIOENCODING="utf-8", VSSCRIPT_PATH=str(site / "vapoursynth/vsscript.dll"),
               RIFE_TRT_CACHE_DIR=str(portable / "config/cache/rife-trt"))
    env["PATH"] = os.pathsep.join(str(p) for p in (
        python, site, site / "vapoursynth", site / "torch/lib",
        site / "torch_tensorrt/lib", site / "tensorrt_libs", site / "tensorrt_rtx_libs"
    )) + os.pathsep + os.pathsep.join(str(Path(env.get("SystemRoot", r"C:\Windows")) / p)
                                     for p in ("System32", ""))
    command = [str(portable / "mpv/mpv.exe"), str(args.sample.resolve()),
               f"--config-dir={config}", "--load-scripts=no", "--audio=no",
               "--loop-file=inf", "--geometry=960x540", "--force-window=yes",
               "--input-terminal=no", "--terminal=no", f"--input-ipc-server={name}",
               f"--log-file={log}", "--msg-level=all=warn,autorife=info,autovsr=info"]
    if not args.no_rife:
        command.append(f"--script={config / 'scripts/autorife.lua'}")
    command.append(f"--script={config / 'scripts/autovsr.lua'}")
    command.append(f"--script={config / 'scripts/playback_trc.lua'}")
    started = time.monotonic()
    process = subprocess.Popen(command, env=env, cwd=portable)
    pipe = None
    request_id = 0

    def request(*command):
        nonlocal request_id
        request_id += 1
        pipe.send_bytes((json.dumps({"command": command, "request_id": request_id}) + "\n").encode())
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"mpv exited unexpectedly: {process.returncode}; {log}")
            if pipe.poll(0.2):
                for line in pipe.recv_bytes().splitlines():
                    response = json.loads(line)
                    if response.get("request_id") == request_id:
                        if response.get("error") != "success":
                            if command == ("get_property", "estimated-vf-fps") and response.get("error") == "property unavailable":
                                return None
                            raise RuntimeError(f"{command}: {response}; {log}")
                        return response.get("data")
        raise TimeoutError(f"mpv IPC request timed out: {command}; {log}")

    def snapshot():
        deadline = time.monotonic() + 20
        while True:
            try:
                return {key: request("get_property", key) for key in (
                    "time-pos", "vf", "estimated-vf-fps", "video-out-params", "video-target-params",
                    "frame-drop-count", "decoder-frame-drop-count")}
            except RuntimeError as exc:
                if "property unavailable" not in str(exc) or time.monotonic() >= deadline:
                    raise
                time.sleep(0.2)

    try:
        deadline = time.monotonic() + args.startup_timeout
        while time.monotonic() < deadline:
            if process.poll() is not None:
                raise RuntimeError(f"mpv startup failed: {process.returncode}; {log}")
            try:
                pipe = Client("\\\\.\\pipe\\" + name, family="AF_PIPE")
                break
            except OSError:
                time.sleep(0.2)
        if pipe is None:
            raise TimeoutError(f"mpv IPC startup timed out; {log}")
        while time.monotonic() < deadline:
            try:
                first = snapshot()
                if first["video-out-params"] and first["time-pos"] > 0:
                    break
            except TimeoutError:
                continue
            except RuntimeError as exc:
                if "property unavailable" not in str(exc):
                    raise
            time.sleep(0.5)
        else:
            raise TimeoutError(f"mpv playback did not start; {log}")
        startup_seconds = time.monotonic() - started
        time.sleep(args.seconds)
        states = [snapshot()]
        if args.expect_hdr_output:
            target = states[0]["video-target-params"]
            if args.expect_hdr_output == "scrgb":
                assert target["pixelformat"] == "rgba16hf" and target["gamma"] == "scrgb", target
            else:
                assert target["gamma"] == "pq" and target["primaries"] == "bt.2020", target
        switch_seconds = []
        assert states[0]["time-pos"] != first["time-pos"], "Playback stopped advancing"
        active = any(f.get("label") == "rife" for f in states[0]["vf"])
        if args.wait_rife_timeout and not active:
            ready_deadline = time.monotonic() + args.wait_rife_timeout
            while time.monotonic() < ready_deadline:
                time.sleep(1)
                ready = snapshot()
                if any(f.get("label") == "rife" for f in ready["vf"]):
                    states.append(ready)
                    active = True
                    break
            assert active, f"Background RIFE cache was not activated; {log}"
        if args.expect_no_rife:
            assert not active, f"RIFE should be inactive: {states[0]}"
        elif not args.no_rife and not active:
            raise AssertionError(f"RIFE is not active: {states[0]}; {log}")
        for _ in range(args.switches):
            previous_position = states[-1]["time-pos"]
            switch_started = time.monotonic()
            request("keypress", "F9")
            time.sleep(3)
            state = snapshot()
            while state["time-pos"] == previous_position and time.monotonic() - switch_started < 20:
                time.sleep(0.2)
                state = snapshot()
            assert state["time-pos"] != previous_position, f"Playback stopped advancing after F9; {log}"
            assert state["video-out-params"], f"Video output disappeared after F9; {log}"
            states.append(state)
            switch_seconds.append(time.monotonic() - switch_started)
        request("keypress", "F8")
        time.sleep(1)
        vsr_off = request("get_property", "vf")
        for f in vsr_off:
            if f.get("label") == "vsr":
                assert f["params"].get("nvidia-true-hdr") == "yes", vsr_off
                assert float(f["params"]["scale"]) == 1 and "scaling-mode" not in f["params"], vsr_off
        request("keypress", "F8")
        time.sleep(1)
        vsr_on = request("get_property", "vf")
        if args.expect_rtx_hdr:
            for chain in (states[0]["vf"], vsr_off, vsr_on):
                vpp = [f for f in chain if f.get("label") == "vsr"]
                assert len(vpp) == 1 and vpp[0]["params"].get("nvidia-true-hdr") == "yes", chain
            for output in (states[0]["video-out-params"], request("get_property", "video-out-params")):
                assert output["gamma"] == "pq" and output["primaries"] == "bt.2020", output
        request("screenshot-to-file", str(screenshot), "window")
        from PIL import Image, ImageStat
        with Image.open(screenshot) as image:
            assert max(ImageStat.Stat(image.convert("RGB")).stddev) > 2, "Blank rendering"
        request("keypress", "q")
        assert process.wait(timeout=15) == 0, process.returncode
        text = log.read_text("utf-8", errors="replace")
        for error in ("Lua error", "Traceback (most recent call last)", "Error loading script",
                      "Failed to create a video processor output view", "Failed to initialize video filter"):
            assert error not in text, f"{error}: {log}"
        print(json.dumps({"backend": profile["backend"], "sample": args.sample.name,
                          "startup_seconds": startup_seconds,
                          "switch_seconds": switch_seconds,
                          "states": states, "vsr_off": vsr_off, "vsr_on": vsr_on,
                          "log": str(log), "screenshot": str(screenshot)}, ensure_ascii=True))
    finally:
        if pipe is not None:
            pipe.close()
        if process.poll() is None:
            process.kill()
            process.wait(timeout=10)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
import argparse
import json
import shutil
import subprocess
import sys
import time
from typing import Any, Dict, List, Tuple

import pychromecast


def _json(obj: Any) -> None:
    json.dump(obj, sys.stdout, separators=(",", ":"), ensure_ascii=False)
    sys.stdout.write("\n")


def _connect(host: str, timeout: float) -> Tuple[Any, Any]:
    chromecasts, browser = pychromecast.get_chromecasts(
        known_hosts=[host],
        tries=1,
        retry_wait=0,
        timeout=timeout,
    )
    if not chromecasts:
        try:
            browser.stop_discovery()
        except Exception:
            pass
        raise RuntimeError(f"No Cast device found at {host}.")

    cast = chromecasts[0]
    cast.wait(timeout=timeout)
    return cast, browser


def cmd_list(timeout: float) -> None:
    attempts = 3
    end_by = time.monotonic() + max(0.5, timeout)
    out: List[Dict[str, Any]] = []

    for i in range(attempts):
        remaining = end_by - time.monotonic()
        if remaining <= 0:
            break

        chromecasts, browser = pychromecast.get_chromecasts(
            timeout=max(0.4, remaining),
            tries=2,
            retry_wait=0.25,
        )
        try:
            # Deduplicate by host across discovery attempts.
            seen_hosts = {d["host"] for d in out}
            for c in chromecasts:
                info = c.cast_info
                if info.host in seen_hosts:
                    continue
                out.append(
                    {
                        "name": c.name,
                        "host": info.host,
                        "uuid": str(info.uuid) if info.uuid else None,
                    }
                )
                seen_hosts.add(info.host)
        finally:
            browser.stop_discovery()

        if out:
            break
        if i < attempts - 1:
            time.sleep(0.2)

    _json(out)


def _status_dict(cast: Any) -> Dict[str, Any]:
    st = cast.status
    app = getattr(st, "display_name", None)
    return {
        "name": cast.name,
        "host": cast.cast_info.host,
        "volume_level": getattr(st, "volume_level", None),
        "volume_muted": getattr(st, "volume_muted", None),
        "app_display_name": app,
    }


def cmd_status(host: str, timeout: float) -> None:
    cast, browser = _connect(host, timeout)
    try:
        _json(_status_dict(cast))
    finally:
        browser.stop_discovery()
        cast.disconnect()


def cmd_set_volume(host: str, percent: float, timeout: float) -> None:
    level = max(0.0, min(1.0, percent / 100.0))
    cast, browser = _connect(host, timeout)
    try:
        cast.set_volume(level)
        cast.wait(timeout=timeout)
        _json(_status_dict(cast))
    finally:
        browser.stop_discovery()
        cast.disconnect()


def cmd_set_mute(host: str, muted: bool, timeout: float) -> None:
    cast, browser = _connect(host, timeout)
    try:
        cast.set_volume_muted(muted)
        cast.wait(timeout=timeout)
        _json(_status_dict(cast))
    finally:
        browser.stop_discovery()
        cast.disconnect()


def _adb_connect(adb_path: str, serial: str, timeout: float) -> None:
    # adb connect can exit 0 even on failure; check output too.
    p = subprocess.run(
        [adb_path, "connect", serial],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout,
    )
    out = (p.stdout + "\n" + p.stderr).strip()
    if p.returncode != 0 or "failed" in out.lower() or "unable" in out.lower():
        raise RuntimeError(out or f"adb connect {serial} failed.")


def cmd_power(host: str, state: str, port: int, timeout: float) -> None:
    adb = shutil.which("adb")
    if not adb:
        raise RuntimeError("adb not found. Install Android platform-tools (e.g. `brew install android-platform-tools`).")

    serial = f"{host}:{port}"
    _adb_connect(adb, serial, timeout)

    # Android keycodes:
    # - 224: WAKEUP
    # - 223: SLEEP
    keycode = "224" if state == "on" else "223"
    p = subprocess.run(
        [adb, "-s", serial, "shell", "input", "keyevent", keycode],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        text=True,
        timeout=timeout,
    )
    if p.returncode != 0:
        msg = (p.stderr or p.stdout).strip()
        raise RuntimeError(msg or f"adb keyevent failed (exit {p.returncode}).")

    _json({"ok": True, "state": state, "host": host, "port": port})


def main() -> int:
    p = argparse.ArgumentParser(prog="tvctl.py", add_help=True)
    sub = p.add_subparsers(dest="cmd", required=True)

    p_list = sub.add_parser("list", help="List Cast devices on the LAN (JSON)")
    p_list.add_argument("--timeout", type=float, default=2.5)

    p_status = sub.add_parser("status", help="Get device status (JSON)")
    p_status.add_argument("--host", required=True)
    p_status.add_argument("--timeout", type=float, default=2.5)

    p_vol = sub.add_parser("set-volume", help="Set volume as percent (0-100)")
    p_vol.add_argument("--host", required=True)
    p_vol.add_argument("--percent", required=True, type=float)
    p_vol.add_argument("--timeout", type=float, default=3.0)

    p_mute = sub.add_parser("set-mute", help="Mute/unmute")
    p_mute.add_argument("--host", required=True)
    p_mute.add_argument("--muted", required=True, choices=["true", "false"])
    p_mute.add_argument("--timeout", type=float, default=3.0)

    p_power = sub.add_parser("power", help="Power on/off via adb (Android TV / Google TV).")
    p_power.add_argument("--host", required=True)
    p_power.add_argument("--state", required=True, choices=["on", "off"])
    p_power.add_argument("--port", type=int, default=5555)
    p_power.add_argument("--timeout", type=float, default=4.0)

    args = p.parse_args()

    try:
        if args.cmd == "list":
            cmd_list(args.timeout)
        elif args.cmd == "status":
            cmd_status(args.host, args.timeout)
        elif args.cmd == "set-volume":
            cmd_set_volume(args.host, args.percent, args.timeout)
        elif args.cmd == "set-mute":
            cmd_set_mute(args.host, args.muted == "true", args.timeout)
        elif args.cmd == "power":
            cmd_power(args.host, args.state, args.port, args.timeout)
        else:
            raise RuntimeError(f"Unknown command: {args.cmd}")
        return 0
    except Exception as e:
        sys.stderr.write(str(e).strip() + "\n")
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

#!/usr/bin/env python3
"""Generic self-contained app payload for macOS native capability tests."""
import argparse
import base64
import json
import os
import platform
import subprocess
import sys
import time
import uuid
from pathlib import Path


def resource_root() -> Path:
    return Path(os.environ["SYNTH_RESOURCE_ROOT"])


def call_keychain(helper: Path, operation: str, account: str, value: bytes | None = None) -> dict:
    request = {"op": operation, "account": account}
    if value is not None:
        request["value_b64"] = base64.b64encode(value).decode("ascii")
    result = subprocess.run([str(helper)], input=json.dumps(request).encode(),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            timeout=8, check=False)
    if result.returncode:
        raise RuntimeError("synthetic native helper failed: " + result.stdout.decode("utf-8", "replace")[:200])
    return json.loads(result.stdout)


def selftest() -> int:
    root = resource_root()
    helper = root / "native" / "KeychainAgent"
    easytier = root / "easytier" / "easytier-core"
    if not helper.is_file() or not easytier.is_file():
        raise RuntimeError("embedded native runtime missing")
    account = "com.example.native-capability-test.app-" + str(uuid.uuid4())
    first = uuid.uuid4().bytes
    second = uuid.uuid4().bytes
    try:
        call_keychain(helper, "set", account, first)
        if base64.b64decode(call_keychain(helper, "get", account)["value_b64"]) != first:
            raise RuntimeError("Keychain create/read mismatch")
        call_keychain(helper, "set", account, second)
        if base64.b64decode(call_keychain(helper, "get", account)["value_b64"]) != second:
            raise RuntimeError("Keychain update mismatch")
    finally:
        call_keychain(helper, "delete", account)
    version = subprocess.run([str(easytier), "--version"], capture_output=True,
                             text=True, timeout=8, check=True).stdout.strip()
    print(json.dumps({"result": "SYNTHETIC_APP_PASS", "arch": platform.machine(),
                      "python": sys.version.split()[0], "pyinstaller": True,
                      "easytier": version, "keychain_crud": "PASS"}, sort_keys=True))
    return 0


def worker(state_path: str, max_starts: int, interval: float) -> int:
    target = Path(state_path)
    target.parent.mkdir(parents=True, exist_ok=True)
    count_path = target.with_suffix(".starts")
    try:
        count = int(count_path.read_text()) + 1
    except (OSError, ValueError):
        count = 1
    count_path.write_text(str(count))
    if count > max_starts:
        target.unlink(missing_ok=True)
        print(json.dumps({"event": "restart_budget_exhausted", "starts": count}), flush=True)
        return 0
    while True:
        data = {"pid": os.getpid(), "starts": count, "heartbeat": time.time(),
                "arch": platform.machine()}
        temporary = target.with_suffix(".tmp")
        temporary.write_text(json.dumps(data))
        os.replace(temporary, target)
        time.sleep(interval)


def main() -> int:
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("selftest")
    task = sub.add_parser("worker")
    task.add_argument("--state", required=True)
    task.add_argument("--max-starts", type=int, default=4)
    task.add_argument("--interval", type=float, default=1.0)
    args = parser.parse_args()
    if args.command == "selftest":
        return selftest()
    return worker(args.state, args.max_starts, args.interval)


if __name__ == "__main__":
    raise SystemExit(main())

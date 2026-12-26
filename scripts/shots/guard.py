#!/usr/bin/env python3
"""Restrict historical screenshot harnesses to an explicit, isolated capture run."""
import hashlib
import json
import os
from pathlib import Path
import subprocess

repo = Path(__file__).resolve().parents[2]
root = Path(os.environ["TALLY_SHOT_ROOT"]).resolve()
run = Path(os.environ["TALLY_SHOT_RUN"]).resolve()
udid = os.environ["TALLY_SHOT_UDID"]
if root == repo or not (root / ".git").is_file():
    raise SystemExit("Use an isolated Git worktree; the primary checkout is excluded.")
if run.parent != Path("/private/tmp") or not run.name.startswith("tally-shots-"):
    raise SystemExit("Capture output must be /private/tmp/tally-shots-<run>.")
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "--json"]))
matches = [d for group in devices["devices"].values() for d in group if d["udid"] == udid]
if len(matches) != 1 or not matches[0]["name"].startswith("Codex Tally Shots "):
    raise SystemExit("Use a newly created simulator named 'Codex Tally Shots <run>'.")
inputs = {
    str(p.relative_to(root)): hashlib.sha256(p.read_bytes()).hexdigest()
    for folder in ("finance", "financeUITests", "PayLogWidget", "PayLogNotificationContent")
    for p in sorted((root / folder).rglob("*"))
    if p.is_file() and p.suffix in (".swift", ".plist")
}
state = {"root": str(root), "udid": udid, "inputs": inputs}
run.mkdir(parents=True, exist_ok=True)
manifest = run / "capture-inputs.json"
if manifest.exists() and json.loads(manifest.read_text()) != state:
    raise SystemExit("Run directory belongs to different source or a different simulator; choose a fresh run.")
manifest.write_text(json.dumps(state, indent=2) + "\n")
print("Capture isolation and source manifest verified.")

#!/usr/bin/env python3
"""Run the unmodified canonical Mac trace binary over every copied input, with no model."""
from pathlib import Path
import argparse,json,subprocess,hashlib
p=argparse.ArgumentParser();p.add_argument('--payload',type=Path,required=True);p.add_argument('--trace',type=Path,required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args();m=json.load(open(a.payload/'manifest.json'));a.out.mkdir(parents=True,exist_ok=True)
for f in m['files']:
 src=a.payload/'inputs'/f['relative_path'];assert hashlib.sha256(src.read_bytes()).hexdigest()==f['sha256'];out=(a.out/f['relative_path']).with_suffix('.jsonl');out.parent.mkdir(parents=True,exist_ok=True)
 with out.with_suffix('.log').open('w') as log:
  r=subprocess.run([str(a.trace),'--keys',str(a.payload/'keys.json'),'--file',str(src),'--no-model','--out',str(out)],stdout=log,stderr=subprocess.STDOUT)
 print(f['relative_path'],r.returncode,flush=True)
 if r.returncode:raise SystemExit(r.returncode)

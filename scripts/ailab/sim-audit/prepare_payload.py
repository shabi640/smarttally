#!/usr/bin/env python3
"""Copy the frozen 539+156 inputs; this tool never reads expect.route to select cases."""
from pathlib import Path
import argparse,hashlib,json,shutil
P=argparse.ArgumentParser();P.add_argument('--held539',type=Path,required=True);P.add_argument('--blinddev156',type=Path,required=True);P.add_argument('--output',type=Path,required=True);P.add_argument('--run-id',required=True);a=P.parse_args();ROOT=Path(__file__).resolve().parents[3];proof=json.load(open(ROOT/'scripts/ailab/sim-audit/reuse-proof.json'));a.output.mkdir(parents=True,exist_ok=True);entries=[]
sha=lambda b:hashlib.sha256(b).hexdigest()
for group,folder,want in [('held539',a.held539,539),('blinddev156',a.blinddev156,156)]:
 n=0
 for p in sorted(folder.glob('*.json')):
  b=p.read_bytes();obj=json.loads(b);cases=obj['cases'];relative=group+'/'+p.name;out=a.output/'inputs'/relative;out.parent.mkdir(parents=True,exist_ok=True);out.write_bytes(b);n+=len(cases)
  entries.append({'relative_path':relative,'source_path':str(p.resolve()),'sha256':sha(b),'rows':len(cases),'file_today':obj.get('today'),'file_home':obj.get('home'),'file_templates':(obj.get('vocabulary') or {}).get('template'),'case_today':[{'id':c['id'],'today':c['today']} for c in cases if 'today' in c]})
 assert n==want,(group,n)
keys=(ROOT/'scripts/ailab/corpus/capability-route.json').read_bytes();(a.output/'keys.json').write_bytes(keys)
r={'run_id':a.run_id,'profile':proof['profile'],'production':proof['production'],'production_sha256':proof['production_sha256'],'canonical_trace_sha256':proof['canonical_trace_sha256'],'keys_sha256':sha(keys),'files':entries,'rows':sum(x['rows'] for x in entries),'route_filter':'none','input_copy':'exact bytes; no expected-route selection or rewrite'}
(a.output/'manifest.json').write_text(json.dumps(r,ensure_ascii=False,indent=2)+'\n');print(json.dumps({'files':len(entries),'rows':r['rows'],'manifest_sha256':sha((a.output/'manifest.json').read_bytes())}))

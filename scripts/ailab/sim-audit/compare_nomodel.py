#!/usr/bin/env python3
"""Compare every JSON field, keyed by frozen file/id; never change expectations or routes."""
from pathlib import Path
import argparse,json,hashlib,collections
p=argparse.ArgumentParser();p.add_argument('--payload',type=Path,required=True);p.add_argument('--mac',type=Path,required=True);p.add_argument('--sim',type=Path,required=True);p.add_argument('--out',type=Path,required=True);a=p.parse_args();m=json.load(open(a.payload/'manifest.json'));run=json.load(open(a.sim/'run-manifest.json'));a.out.mkdir(parents=True,exist_ok=True)
sha=lambda b:hashlib.sha256(b).hexdigest()
def load(path):
 r={}
 for line in path.read_text().splitlines():
  if not line.strip():continue
  x=json.loads(line);assert x['id'] not in r,(path,x['id']);r[x['id']]=x
 return r
MISSING=object()
def diff(x,y,path='$'):
 if isinstance(x,dict) and isinstance(y,dict):
  return [d for k in sorted(x.keys()|y.keys()) for d in diff(x.get(k,MISSING),y.get(k,MISSING),path+'.'+k)]
 if isinstance(x,list) and isinstance(y,list):
  return [d for i in range(max(len(x),len(y))) for d in diff(x[i] if i<len(x) else MISSING,y[i] if i<len(y) else MISSING,path+'['+str(i)+']')]
 if x is MISSING or y is MISSING:return [{'path':path,'mac':'<absent>' if x is MISSING else x,'sim':'<absent>' if y is MISSING else y}]
 if type(x)!=type(y) or x!=y:return [{'path':path,'mac':x,'sim':y}]
 return []
files=[];changes=[];missing=[];identity=[];n=0;resolved={x['relative_path']:x for x in run['files']};resource=[]
assert run['mode']=='no-model'
resource.extend(diff(m['production_sha256'],run['production_sha256'],'production_sha256'));resource.extend(diff(m['canonical_trace_sha256'],run['canonical_trace_sha256'],'canonical_trace_sha256'));resource.extend(diff(sha((a.payload/'manifest.json').read_bytes()),run['manifest_sha256'],'manifest_sha256'));resource.extend(diff(m['keys_sha256'],run['keys_sha256'],'keys_sha256'))
if 'profile' in m:
 resource.extend(diff(m['profile'],run.get('profile',MISSING),'profile'))
 resource.extend(diff(m['production_sha256'],run.get('actual_source_sha256',MISSING),'actual_source_sha256'))
 resource.extend(diff(m['canonical_trace_sha256'],run.get('actual_trace_sha256',MISSING),'actual_trace_sha256'))
if len(run['files'])!=len(m['files']) or set(resolved)!=set(x['relative_path'] for x in m['files']):
 resource.append({'path':'resolved_file_identity','input':sorted(x['relative_path'] for x in m['files']),'sim':sorted(x['relative_path'] for x in run['files'])})
keys=json.load(open(a.payload/'keys.json'))['allKeys']
for spec in m['files']:
 rel=Path(spec['relative_path']);left=load((a.mac/rel).with_suffix('.jsonl'));right=load((a.sim/rel).with_suffix('.jsonl'));ids=set(left)|set(right);n+=len(ids);mr=[]
 raw=json.load(open(a.payload/'inputs'/rel));rm=resolved[spec['relative_path']]
 input_ids=[c['id'] for c in raw['cases']]
 if len(input_ids)!=len(set(input_ids)) or len(input_ids)!=spec['rows'] or set(input_ids)!=set(left) or set(input_ids)!=set(right) or len(left)!=len(input_ids) or len(right)!=len(input_ids):
  identity.append({'file':str(rel),'input_rows':len(input_ids),'manifest_rows':spec['rows'],'mac_rows':len(left),'sim_rows':len(right),'mac_missing_input_ids':sorted(set(input_ids)-set(left)),'mac_extra_ids':sorted(set(left)-set(input_ids)),'sim_missing_input_ids':sorted(set(input_ids)-set(right)),'sim_extra_ids':sorted(set(right)-set(input_ids))})
 for key in ['home','today']:
  # All current frozen 20 files declare both fields; no fallback parser is introduced.
  assert key in raw,(rel,key);resource.extend(diff(raw[key],rm[key],str(rel)+'.'+key))
 expected_vocab={'categories':'category','currencies':'currency','accounts':'account','merchants':'merchant','templates':'template'}
 for resolved_key,vkey in expected_vocab.items():
  if vkey in raw.get('vocabulary',{}):resource.extend(diff(raw['vocabulary'][vkey],rm[resolved_key],str(rel)+'.'+vkey))
 resource.extend(diff(raw.get('allKeys',keys),rm['allKeys'],str(rel)+'.allKeys'))
 resource.extend(diff(spec['sha256'],rm['input_sha256'],str(rel)+'.input_sha256'))
 resource.extend(diff(spec['case_today'],rm['case_today'],str(rel)+'.case_today'))
 for i in sorted(ids):
  if i not in left or i not in right:missing.append({'file':str(rel),'id':i,'side':'mac' if i not in left else 'sim'});continue
  ds=diff(left[i],right[i])
  if ds:changes.append({'file':str(rel),'id':i,'fields':ds});mr.append(i)
 files.append({'file':str(rel),'rows_mac':len(left),'rows_sim':len(right),'expected_rows':spec['rows'],'changed_cases':len(mr),'mac_sha256':sha((a.mac/rel).with_suffix('.jsonl').read_bytes()),'sim_sha256':sha((a.sim/rel).with_suffix('.jsonl').read_bytes())})
r={'production':m['production'],'mode':'no-model','expected_rows':695,'compared_rows':n,'missing':missing,'input_identity_mismatches':identity,'changed_cases':changes,'changed_fields':sum(len(x['fields']) for x in changes),'resource_mismatches':resource,'files':files,'case_today_overrides_in_frozen_695':sum(len(x['case_today']) for x in m['files']),'denominator_unchanged':run['rows']==n==695,'route_filter':run['route_filter']};(a.out/'comparison.json').write_text(json.dumps(r,ensure_ascii=False,indent=2)+'\n')
lines=['# Canonical Mac vs simulator audit adapter: zero model','','- Production '+m['production'],'- Files '+str(len(files))+', rows '+str(n)+'/695','- Input ID/count mismatches '+str(len(identity)),'- Missing '+str(len(missing))+', changed cases '+str(len(changes))+', changed fields '+str(r['changed_fields']),'- Resource/source/config mismatches '+str(len(resource)),'- Frozen695 case-level today overrides: '+str(r['case_today_overrides_in_frozen_695'])+' (branch retained byte-for-byte; not claimed as extra coverage)','- No route filtering; full JSON dictionaries/arrays/scalars compared.','']
for x in changes:lines.append('- '+x['file']+' '+x['id']+': '+json.dumps(x['fields'],ensure_ascii=False))
(a.out/'comparison.md').write_text('\n'.join(lines)+'\n');print('\n'.join(lines[:9]));raise SystemExit(0 if not missing and not identity and not changes and not resource and r['denominator_unchanged'] else 1)

#!/usr/bin/env python3
"""Copy all Build/Products, verify every entry, and inspect relocated xctestrun paths.
Copy/hash validation is not an execution claim. Use profile_wrapper run --preflight-only
against the copied products before deleting any rebuildable DD intermediates.
"""
from pathlib import Path
import argparse,json,plistlib,shutil
from profile_common import tree_manifest,write_json,file_sha
p=argparse.ArgumentParser();p.add_argument('--products',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--record',type=Path,required=True);p.add_argument('--build-record',type=Path);a=p.parse_args()
source=a.products.resolve();out=a.out.resolve();assert not out.exists() and not a.record.exists(),'refuse existing archive/record'
before=tree_manifest(source)
if a.build_record:
 build=json.load(a.build_record.open());assert before==build['compiled_products']['tree'],'source products not compiled build record'
shutil.copytree(source,out,symlinks=True);copied=tree_manifest(out);assert copied==before,'archive differs'
runs=list(out.glob('*.xctestrun'));assert len(runs)==1
value=plistlib.load(runs[0].open('rb'));paths=[]
for config in value['TestConfigurations']:
 for target in config['TestTargets']:
  host=target['TestHostPath'].replace('__TESTROOT__',str(out));assert '__' not in host and Path(host).exists()
  for key in ['TestHostPath','TestBundlePath','DependentProductPaths']:
   values=target.get(key,[]);values=values if isinstance(values,list) else [values]
   for v in values:
    resolved=v.replace('__TESTROOT__',str(out)).replace('__TESTHOST__',host)
    assert '__' not in resolved and Path(resolved).exists(),f'unresolved copied product: {resolved}'
    paths.append({'target':target.get('BlueprintName'),'key':key,'original':v,'resolved':resolved})
report={'source':str(source),'archive':str(out),'entries':len(before),'files':sum(v['kind']=='file' for v in before.values()),'file_bytes':sum(v.get('bytes',0) for v in before.values()),'entry_differences':0,'tree':copied,'xctestrun_sha256':file_sha(runs[0]),'relocated_target_paths':paths,'build_record_sha256':file_sha(a.build_record) if a.build_record else None,'execution_verified':False,'note':'Complete byte/path archive only; run copied xctestrun zero-model preflight before cache cleanup.'}
write_json(a.record,report);print(json.dumps({k:report[k] for k in ['archive','entries','files','file_bytes','entry_differences','execution_verified']}))

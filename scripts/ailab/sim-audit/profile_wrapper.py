#!/usr/bin/env python3
"""Supported profile entry: verify actual sources before every build/run.
This wrapper never selects cases by expected route or changes model options.
Build and run subcommands require separately assigned machine/model slots.
"""
from pathlib import Path
import argparse,json,os,plistlib,shutil,subprocess,sys,time
from profile_common import PROFILES,actual_identity,tree_manifest,write_json,file_sha
TOOL=Path(__file__).resolve().parent
APP_ID='mingzhouli.paylog.personal.finance'
SELECTOR='financeTests/SimAuditTraceAdapterTests/replayFrozenAudit()'

def checked_identity(a):
 identity=actual_identity(a.source_root,a.reference_repo,a.profile)
 subprocess.run([sys.executable,str(TOOL/'generate_adapter.py'),'--profile',a.profile,'--source-root',str(a.source_root),'--reference-repo',str(a.reference_repo),'--check'],check=True,stdout=subprocess.DEVNULL)
 return identity

def capacity(path):
 free=shutil.disk_usage(path).free
 assert free>=8*1024**3,f'disk free {free/1024**3:.2f} GiB < 8 GiB; stop'
 return free

def fresh(path):
 path=path.resolve();assert not path.exists(),f'refuse existing record/output: {path}'
 path.mkdir(parents=True);return path

def products_record(products):
 products=products.resolve();runs=list(products.glob('*.xctestrun'));assert len(runs)==1,'expected exactly one xctestrun'
 return {'products':str(products),'xctestrun':runs[0].name,'tree':tree_manifest(products)}

def run_command(command,log,env=None,cwd=None):
 with log.open('x') as stream:
  started=time.time();rc=subprocess.run(command,cwd=cwd,env=env,stdout=stream,stderr=subprocess.STDOUT).returncode
  stream.write(f'\nWRAPPER_EXIT={rc}\n')
 return {'command':command,'exit':rc,'seconds':time.time()-started,'log_sha256':file_sha(log)}

def app_path(products):
 apps=[p for p in products.glob('Debug-iphonesimulator/*.app') if (p/'Info.plist').exists() and plistlib.load((p/'Info.plist').open('rb')).get('CFBundleIdentifier')==APP_ID]
 assert len(apps)==1,'actual App ID not uniquely found'
 return apps[0]

def container(udid):
 return Path(subprocess.check_output(['xcrun','simctl','get_app_container',udid,APP_ID,'data'],text=True).strip())

def validate_payload(payload,identity):
 m=json.load((payload/'manifest.json').open());proof=json.load((Path(identity['source_root'])/'scripts/ailab/sim-audit/reuse-proof.json').open())
 for k in ['profile','production','production_sha256','canonical_trace_sha256']:
  assert m[k]==proof[k],f'payload {k} is not selected profile'
 assert len(m['files'])==20 and sum(x['rows'] for x in m['files'])==695,'not the frozen 20-file/695 denominator'
 assert len({x['relative_path'] for x in m['files']})==20,'duplicate file entries'
 for f in m['files']:
  rel=Path(f['relative_path']);assert not rel.is_absolute() and '..' not in rel.parts
  src=payload/'inputs'/rel;assert file_sha(src)==f['sha256'],'changed input bytes'
  cases=json.loads(src.read_bytes())['cases'];assert len(cases)==f['rows']
  ids=[c['id'] for c in cases];assert len(set(ids))==len(ids),'duplicate input IDs'
 assert file_sha(payload/'keys.json')==m['keys_sha256'],'changed keys bytes'
 return m

p=argparse.ArgumentParser(description=__doc__)
p.add_argument('action',choices=['check','build','run'])
p.add_argument('--profile',choices=PROFILES,required=True)
p.add_argument('--source-root',type=Path,required=True)
p.add_argument('--reference-repo',type=Path,default=TOOL.parents[2])
p.add_argument('--record-dir',type=Path)
p.add_argument('--dd',type=Path);p.add_argument('--udid');p.add_argument('--build-slot-label')
p.add_argument('--build-record',type=Path);p.add_argument('--products',type=Path)
p.add_argument('--payload',type=Path);p.add_argument('--run-id');p.add_argument('--file')
p.add_argument('--mode',choices=['no-model','model'],default='no-model')
p.add_argument('--model-slot-label');p.add_argument('--preflight-only',action='store_true');p.add_argument('--negative-source-root',type=Path)
a=p.parse_args();a.source_root=a.source_root.resolve();a.reference_repo=a.reference_repo.resolve()
# This check precedes all simulator/Xcode calls and any output mutation.
identity=checked_identity(a)
if a.action=='check':
 print(json.dumps(identity,ensure_ascii=False,indent=2));raise SystemExit(0)
assert a.record_dir and a.udid and a.build_slot_label,'assigned build slot, UDID and a fresh record directory are required'
if a.action=='build':
 assert a.dd,'explicit profile DD required'
 free=capacity(a.dd.parent);record=fresh(a.record_dir)
 command=['xcodebuild','build-for-testing','-project','finance.xcodeproj','-scheme','finance','-configuration','Debug','-destination','id='+a.udid,'-derivedDataPath',str(a.dd)]
 result=run_command(command,record/'build.log',cwd=a.source_root)
 after=checked_identity(a);assert after==identity,'source changed during build'
 report={'action':'build','python_executable':sys.executable,'python_version':sys.version,'slot':a.build_slot_label,'udid':a.udid,'free_bytes_before':free,'identity':identity,'identity_after':after,'xcode':result}
 if result['exit']==0:report['compiled_products']=products_record(a.dd/'Build/Products')
 write_json(record/'build-record.json',report);print(json.dumps({'exit':result['exit'],'record':str(record/'build-record.json')}));raise SystemExit(result['exit'])
# A run is bound to actual sources, the exact generated test, and the exact compiled products.
assert a.build_record and a.payload and a.run_id,'build record, payload and new run_id required'
assert a.mode!='model' or a.model_slot_label,'real inference requires an explicitly assigned model slot'
assert a.mode!='model' or a.file,'real inference must use an exact natural-file batch'
assert not a.preflight_only or a.mode=='no-model','preflight must stay zero-model'
assert not a.negative_source_root or (a.preflight_only and a.mode=='no-model'),'scratch source failure probe cannot enter replay or model mode'
assert a.run_id and '/' not in a.run_id and '..' not in a.run_id,'invalid run_id'
build=json.load(a.build_record.open());assert build['xcode']['exit']==0,'unsuccessful build'
assert build['identity']==identity,'actual source/test identity differs from compiled build record'
compiled=build['compiled_products'];products=(a.products or Path(compiled['products'])).resolve()
assert tree_manifest(products)==compiled['tree'],'products differ from compiled build record'
assert (products/compiled['xctestrun']).is_file()
m=validate_payload(a.payload,identity)
if a.file:assert sum(x['relative_path']==a.file for x in m['files'])==1,'exact natural file not found'
free=capacity(a.record_dir.parent);record=fresh(a.record_dir)
subprocess.run(['xcrun','simctl','install',a.udid,str(app_path(products))],check=True)
data_root=container(a.udid)/'Documents/SimAudit';data_root.mkdir(parents=True,exist_ok=True)
assert not (data_root/'output'/a.run_id).exists(),'run_id already exists in simulator; refuse overwrite'
# Only input bytes and the current control manifest are staged. Existing output evidence is untouched.
for spec in m['files']:
 dst=data_root/'inputs'/spec['relative_path'];dst.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(a.payload/'inputs'/spec['relative_path'],dst)
shutil.copy2(a.payload/'keys.json',data_root/'keys.json')
previous_manifest=file_sha(data_root/'manifest.json') if (data_root/'manifest.json').exists() else None
m['run_id']=a.run_id;write_json(data_root/'manifest.json',m);write_json(record/'staged-manifest.json',m)
env=os.environ.copy();env.update({'TEST_RUNNER_TZ':'Europe/London','TEST_RUNNER_PAYLOG_SIM_AUDIT':'1','TEST_RUNNER_PAYLOG_SIM_AUDIT_MODE':a.mode})
# Do not inherit a prior batch's selectors or preflight switch.
for key in ['TEST_RUNNER_PAYLOG_SIM_AUDIT_FILE','TEST_RUNNER_PAYLOG_SIM_AUDIT_PREFLIGHT_ONLY','TEST_RUNNER_PAYLOG_SIM_AUDIT_NEGATIVE_SOURCE_ROOT']:env.pop(key,None)
if a.file:env['TEST_RUNNER_PAYLOG_SIM_AUDIT_FILE']=a.file
if a.preflight_only:env['TEST_RUNNER_PAYLOG_SIM_AUDIT_PREFLIGHT_ONLY']='1'
if a.negative_source_root:env['TEST_RUNNER_PAYLOG_SIM_AUDIT_NEGATIVE_SOURCE_ROOT']=str(a.negative_source_root.resolve())
command=['xcodebuild','test-without-building','-xctestrun',str(products/compiled['xctestrun']),'-destination','id='+a.udid,'-only-testing:'+SELECTOR,'-parallel-testing-enabled','NO','-maximum-concurrent-test-simulator-destinations','1','-collect-test-diagnostics','never','-resultBundlePath',str(record/'result.xcresult')]
result=run_command(command,record/'test.log',env=env,cwd=a.source_root)
# Re-query after Xcode: App container UUID may migrate even without a new device.
new_container=container(a.udid);output=new_container/'Documents/SimAudit/output'/a.run_id
if output.exists():shutil.copytree(output,record/'output',symlinks=True)
post_identity=checked_identity(a)
products_unchanged=tree_manifest(products)==compiled['tree']
report={'action':'run','python_executable':sys.executable,'python_version':sys.version,'slot':a.build_slot_label,'model_slot':a.model_slot_label,'mode':a.mode,'preflight_only':a.preflight_only,'negative_source_root':str(a.negative_source_root.resolve()) if a.negative_source_root else None,'run_id':a.run_id,'selected_file':a.file,'udid':a.udid,'free_bytes_before':free,'identity':identity,'identity_after':post_identity,'build_record_sha256':file_sha(a.build_record),'products':str(products),'products_unchanged_after':products_unchanged,'xctestrun_sha256':file_sha(products/compiled['xctestrun']),'payload_manifest_sha256':file_sha(a.payload/'manifest.json'),'staged_manifest_sha256':file_sha(record/'staged-manifest.json'),'previous_control_manifest_sha256':previous_manifest,'data_container_after':str(new_container),'exported_output':tree_manifest(record/'output') if (record/'output').exists() else None,'xcode':result}
write_json(record/'run-record.json',report)
assert post_identity==identity,'source changed during run'
assert products_unchanged,'products changed during run'
print(json.dumps({'exit':result['exit'],'record':str(record/'run-record.json')}));raise SystemExit(result['exit'])

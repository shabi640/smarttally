#!/usr/bin/env python3
"""Create a verified App-source archive for an explicit profile; never edit the final tree."""
from pathlib import Path
import argparse,subprocess,hashlib,json,shutil,os,sys
from profile_common import PROFILES,write_json,file_sha,tree_manifest,actual_identity
T=Path(__file__).resolve().parent;default_repo=T.parents[2]
p=argparse.ArgumentParser();p.add_argument('--profile',choices=PROFILES,required=True);p.add_argument('--reference-repo',type=Path,default=default_repo);p.add_argument('--out',type=Path,required=True);p.add_argument('--record',type=Path,required=True);a=p.parse_args();assert not a.out.exists();a.out.mkdir(parents=True);ref=PROFILES[a.profile]
entries=subprocess.check_output(['git','-C',str(a.reference_repo),'ls-tree','-r','-z',ref]).split(b'\0');rows=[]
for item in entries:
 if not item:continue
 meta,name=item.split(b'\t');mode,kind,oid=meta.decode().split();name=name.decode()
 if name.startswith(('docs/','scratchpad/')):continue
 assert kind=='blob',name
 data=subprocess.check_output(['git','-C',str(a.reference_repo),'show',ref+':'+name]);p=a.out/name;p.parent.mkdir(parents=True,exist_ok=True)
 if mode=='120000':p.symlink_to(data.decode())
 else:p.write_bytes(data);p.chmod(0o755 if mode=='100755' else 0o644)
 actual=os.readlink(p).encode() if p.is_symlink() else p.read_bytes();git_sha=hashlib.sha1(b'blob '+str(len(actual)).encode()+b'\0'+actual).hexdigest();assert git_sha==oid;rows.append({'path':name,'git_blob':oid,'bytes':len(data),'mode':mode})
# Only the test-only harness is added to the archived App source.
tools=a.out/'scripts/ailab/sim-audit';shutil.copytree(T,tools,dirs_exist_ok=False,ignore=shutil.ignore_patterns('__pycache__'))
subprocess.run([sys.executable,str(T/'generate_adapter.py'),'--profile',a.profile,'--source-root',str(a.out),'--reference-repo',str(a.reference_repo)],check=True)
write_json(a.record,{'profile':a.profile,'production':ref,'python_executable':sys.executable,'python_version':sys.version,'snapshot':str(a.out.resolve()),'verified_git_files':len(rows),'verified_git_bytes':sum(x['bytes'] for x in rows),'excluded_only':['docs/','scratchpad/'],'files':rows,'harness_added_only':['financeTests/SimAuditTraceAdapterTests.swift','scripts/ailab/sim-audit/'],'reuse_proof_sha256':file_sha(tools/'reuse-proof.json'),'actual_identity':actual_identity(a.out,a.reference_repo,a.profile),'harness_files':tree_manifest(tools)});print(json.dumps({'profile':a.profile,'files':len(rows),'bytes':sum(x['bytes'] for x in rows),'snapshot':str(a.out)}))

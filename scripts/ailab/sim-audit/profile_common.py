"""Shared, explicit audit profiles and source/product identity helpers."""
from pathlib import Path
import hashlib,json,os,subprocess
PROFILES={'r8':'43565def28580cf29f04c145f74308c678b91781','r9':'090e1adc04534983c8f4a020898e97936c7c1cfe'}
NAMES=['AssistantLexiconL10n','AssistantRouter','AssistantDeltaSchema','LedgerQuerySchema','LedgerEditSchema','LedgerSentenceSchema','AssistantThread','AmountFieldText','MoneyRounding']
def sha(data):return hashlib.sha256(data).hexdigest()
def file_sha(path):
 h=hashlib.sha256()
 with Path(path).open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def actual_identity(root,repo,profile):
 root=Path(root).resolve();repo=Path(repo).resolve();ref=PROFILES[profile];rows={}
 for relative in ['finance/Services/'+n+'.swift' for n in NAMES]+['scripts/ailab/trace/Sources/main.swift']:
  data=(root/relative).read_bytes();expected=subprocess.check_output(['git','-C',str(repo),'show',ref+':'+relative]);assert data==expected,'source is not frozen '+profile+': '+relative;rows[relative]=sha(data)
 return {'profile':profile,'production':ref,'source_root':str(root),'actual_source_sha256':rows,'generated_test_sha256':file_sha(root/'financeTests/SimAuditTraceAdapterTests.swift'),'reuse_proof_sha256':file_sha(root/'scripts/ailab/sim-audit/reuse-proof.json')}
def tree_manifest(root):
 root=Path(root);rows={}
 for p in sorted(root.rglob('*')):
  k=str(p.relative_to(root))
  if p.is_symlink():rows[k]={'kind':'symlink','target':os.readlink(p)}
  elif p.is_file():rows[k]={'kind':'file','bytes':p.stat().st_size,'sha256':file_sha(p),'executable':bool(p.stat().st_mode&0o111)}
  elif p.is_dir():rows[k]={'kind':'directory'}
 return rows
def write_json(path,value):
 p=Path(path);p.parent.mkdir(parents=True,exist_ok=True);p.write_text(json.dumps(value,ensure_ascii=False,indent=2)+'\n')

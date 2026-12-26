#!/usr/bin/env python3
"""只在临时 Analyzer 副本插入两条 usage 观察语句，生产文件不动。"""
from pathlib import Path
import subprocess,sys,json,hashlib
root=Path(__file__).resolve().parents[4]
out=Path(sys.argv[1] if len(sys.argv)>1 else '/private/tmp/tally-receipt-probe');out.mkdir(parents=True,exist_ok=True)
original=root/'finance/Services/TransactionAIAnalyzer.swift'
s=original.read_text();a='            // 约束模式下 amount 是个字符串枚举';assert a in s
s=s.replace(a,'            ProbeMetrics.capture(response.usage)\n'+a)
a='        } catch {\n            // ⭐ 2026-09-22';assert a in s
s=s.replace(a,'        } catch {\n            ProbeMetrics.capture(session.usage)\n            // ⭐ 2026-09-22')
copy=out/'TransactionAIAnalyzer.swift';copy.write_text(s)
files=['finance/Localization.swift','finance/Localization+Translations.swift','finance/TransactionSharedEntities.swift','finance/LedgerIntentError.swift','finance/Services/FMErrorMapping.swift','finance/Services/DraftAudit.swift','finance/Services/MoneyRounding.swift','finance/Services/MinorUnitReading.swift','finance/Services/CurrencyMarks.swift','finance/Services/ReceiptOCR.swift','finance/Services/GlyphVerifier.swift']
sources=[root/f for f in files]
(out/'inputs.json').write_text(json.dumps({str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest() for p in [original,*sources]},indent=2)+'\n')
cmd=['xcrun','swiftc','-parse-as-library','-O','-target','arm64-apple-macos27.0','-module-cache-path',str(out/'ModuleCache'),str(Path(__file__).with_name('Bench.swift')),str(copy),*[str(p) for p in sources],'-o',str(out/'receipt-probe')]
with (out/'build.log').open('w') as log: code=subprocess.call(cmd,stdout=log,stderr=log)
print('probe build exit',code,'log',out/'build.log');sys.exit(code)

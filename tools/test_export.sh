#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/export.XXXXXXXX")
python3 - "$T" <<'PY'
import pathlib,sys
p=pathlib.Path('Sources/Drop.swift').read_text();a=pathlib.Path('Sources/AutoWatch.swift').read_text()
pathlib.Path(sys.argv[1],'Rules.swift').write_text('import AppKit\n'+p[p.index('struct FinishJudge'):].split('\n}',1)[0]+'\n}\n'+a[a.index('struct AWState'):].split('enum AWRule',1)[0]+'enum AWRule'+a.split('enum AWRule',1)[1].split('\n}',1)[0]+'\n}\n')
PY
swiftc "$T/Rules.swift" tools/export.swift -o "$T/test" && "$T/test"

#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/workspace.XXXXXXXX")
python3 - "$T" <<'PY'
import pathlib,sys
src=pathlib.Path('Sources/main.swift').read_text().split('if let code = CLI.run')[0]
pathlib.Path(sys.argv[1],'App.swift').write_text(src)
PY
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/App.swift" tools/test_workspace.swift -o "$T/check"
"$T/check"

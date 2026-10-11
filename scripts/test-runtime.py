"""Compile isolated AppKit regressions; never switch the user's real channels."""
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='quota-regression-') as directory:
    fixture = Path(directory)
    source = (root / 'Sources/main.swift').read_text()
    # Expose internals only in this temporary test compilation.
    source = re.sub(r'\b(?:fileprivate|private)\s+', '', source)
    source = source.removesuffix('CodexQuotaBarMain.main()\n')
    source += (root / 'Tests/Regression.swift').read_text()
    (fixture / 'main.swift').write_text(source)
    executable = fixture / 'QuotaRegression'
    subprocess.run(['swiftc', '-framework', 'AppKit', str(fixture / 'main.swift'),
                    '-o', str(executable)], check=True, timeout=90)
    environment = dict(os.environ, CODEX_HOME=directory)
    environment.pop('DEEPSEEK_API_KEY', None)
    subprocess.run([str(executable)], env=environment, check=True, timeout=45)

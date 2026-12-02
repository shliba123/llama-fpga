"""Check that the standalone bring-up export reproduces the original RTL files."""
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile


def test_bringup_rtl():
    prepare = Path(__file__).resolve().parents[1] / 'vivado/qwen35_native16k/prepare.py'
    with tempfile.TemporaryDirectory() as tmp:
        dest = Path(tmp) / 'bringup'
        subprocess.run([sys.executable, prepare, '--bringup-rtl', dest], check=True)
        files = sorted((dest / 'rtl').iterdir())
        manifest = ''.join(f'{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n' for p in files)
        # Sorted file hashes and names from the bring-up and shared RTL at 3957e97.
        assert len(files) == 49
        assert hashlib.sha256(manifest.encode('ascii')).hexdigest() == '10d9437939316c0971de3aa69cbce2446d083480f5d3b9e42ebc94b016a2bf5c'


if __name__ == '__main__':
    test_bringup_rtl()

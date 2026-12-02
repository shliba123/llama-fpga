"""Check the frozen and candidate whole-design Vivado reports and deployed file hashes."""
import argparse
from collections import Counter
import gzip
import hashlib
import json
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
ARCHIVED = HERE.parents[1] / '20261125/qwen35_16k/physical'


def signoff(name):
    old = name == 'original'
    root = ARCHIVED / 'platform' if old else HERE / 'physical' / name

    def report(kind):
        p = root / ('native16k_' + kind + '.rpt')
        return p.read_text() if old else gzip.decompress(p.with_suffix('.rpt.gz').read_bytes()).decode()

    t = report('routed_timing')
    assert 'All user specified timing constraints are met.' in t
    clock = re.search(r'(?m)^clk_pl_0\s+\{[^}]+\}\s+([\d.]+)\s+([\d.]+)[ \t]*$', t)
    assert clock and tuple(map(float, clock.groups())) == (5.0, 200.0)
    lines = t.splitlines()
    idx = next(i for i, line in enumerate(lines) if 'WNS(ns)' in line and 'WHS(ns)' in line)
    wns, _, setup_fails, _, whs, _, hold_fails, *_ = lines[idx+2].split()
    assert float(wns) >= 0 and float(whs) >= 0 and int(setup_fails) == int(hold_fails) == 0
    counts = {key.strip(): int(n) for key, n in re.findall(r'# of ([\w ]+)\.+\s*:\s*(\d+)', report('route'))}
    assert counts['routable nets'] == counts['fully routed nets'] > 0 and not counts['nets with routing errors']
    u = [line.strip().strip('|').split('|') for line in report('utilization').splitlines() if line.startswith('|')]
    header = next(row for row in u if row[0].strip() == 'Instance')
    values = next(row for row in u if row[0].strip() == 'qwen35bd_wrapper' and row[1].strip() == '(top)')
    resources = {k.strip(): int(v.strip()) for k, v in zip(header[2:], values[2:])}
    drc = Counter()
    for rule in re.finditer(r'(?m)^\|\s*[A-Z][A-Z0-9_-]*-\d+\s*\|\s*([^|]+)\|[^|]+\|\s*(\d+)\s*\|', report('drc')):
        drc[rule[1].strip()] += int(rule[2])
    assert not drc['Critical Warning'] and not drc['Error']
    if old:
        products = json.loads((ARCHIVED / 'qualification/signoff_resume.json').read_text())['products']
    else:
        products = json.loads((root / 'build_complete.json').read_text())
    for file, sha in products.items():
        if old:
            raw = ((ARCHIVED / 'runner' if file.endswith('.elf') else root) / file).read_bytes()
        else:
            raw = gzip.decompress((root / (file + '.gz')).read_bytes())
        assert hashlib.sha256(raw).hexdigest() == sha
    return dict(pl_MHz=200, worst_setup_ns=float(wns), worst_hold_ns=float(whs),
                routed_nets=counts['fully routed nets'], routing_errors=0, drc=dict(drc),
                resources=resources, sha256=products)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--partial', action='store_true')
    args = p.parse_args()
    result = {}
    for name in ('original', 'candidate', 'state'):
        if args.partial and name != 'original' and not (HERE / 'physical' / name / 'network_loader.elf.gz').exists():
            continue
        result[name] = signoff(name)
    (HERE / 'whole_design.json').write_text(json.dumps(result, indent=2) + '\n')
    print([(k, v['worst_setup_ns'], v['worst_hold_ns'], v['resources']['Total LUTs']) for k, v in result.items()])

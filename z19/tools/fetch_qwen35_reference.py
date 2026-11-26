#!/usr/bin/env python3
"""Fetch a pinned official Qwen3.5-0.8B snapshot without touching board state."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--transport', choices=['hub', 'curl'], default='hub')
    parser.add_argument('--resolve', action='append', default=[],
                        help='curl HOST:PORT:ADDRESS override; TLS verification stays enabled')
    args = parser.parse_args()
    curl_resolve = [item for value in args.resolve for item in ('--resolve', value)]
    args.output.mkdir(parents=True, exist_ok=True)
    record = args.output / 'model_files.json'
    if record.exists():
        raise ValueError('Preserve the existing completed snapshot')
    pin = args.output / 'model_revision.json'
    if pin.exists():
        info = json.loads(pin.read_text())
    else:
        if args.transport == 'curl':
            raw = subprocess.check_output(['curl', *curl_resolve, '--fail', '--silent', '--show-error',
                '--location', '--max-time', '60', 'https://huggingface.co/api/models/Qwen/Qwen3.5-0.8B'])
            metadata = json.loads(raw)
            info = dict(model='Qwen/Qwen3.5-0.8B', revision=metadata['sha'],
                        repository_files=[x['rfilename'] for x in metadata['siblings']])
        else:
            from huggingface_hub import HfApi
            revision = HfApi().model_info('Qwen/Qwen3.5-0.8B').sha
            info = dict(model='Qwen/Qwen3.5-0.8B', revision=revision)
        pin.write_text(json.dumps(info, indent=2) + '\n')
    if args.transport == 'hub':
        from huggingface_hub import snapshot_download
        snapshot_download(info['model'], revision=info['revision'],
            local_dir=str(args.output / 'model'),
            allow_patterns=['*.json', '*.safetensors', '*.txt', '*.model', '*.jinja', 'README.md', 'LICENSE'])
    else:
        for name in info['repository_files']:
            if not (name.endswith(('.json', '.safetensors', '.txt', '.model', '.jinja'))
                    or name in ['README.md', 'LICENSE']):
                continue
            path = args.output / 'model' / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if path.exists():
                continue
            partial = path.with_name(path.name + '.partial')
            url = f"https://huggingface.co/{info['model']}/resolve/{info['revision']}/{name}"
            subprocess.run(['curl', *curl_resolve, '--fail', '--silent', '--show-error', '--location',
                '--retry', '3', '--max-time', '1200', '--output', str(partial), url], check=True)
            partial.replace(path)
            print('DOWNLOADED', name, path.stat().st_size, flush=True)
    files = {}
    for path in sorted((args.output / 'model').rglob('*')):
        if not path.is_file() or '.cache' in path.relative_to(args.output / 'model').parts:
            continue
        digest = hashlib.sha256()
        with path.open('rb') as stream:
            for block in iter(lambda: stream.read(8 << 20), b''):
                digest.update(block)
        files[str(path.relative_to(args.output / 'model'))] = dict(
            bytes=path.stat().st_size, sha256=digest.hexdigest())
    record.write_text(json.dumps(dict(**info, files=files), indent=2) + '\n')
    print('QWEN35_SNAPSHOT_VERIFIED', info['revision'], len(files), flush=True)


if __name__ == '__main__':
    main()

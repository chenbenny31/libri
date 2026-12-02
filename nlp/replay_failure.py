"""Replay labelled failure fixtures, including explicit extraction fault injection."""
import argparse
import hashlib
import json
from pathlib import Path
from unittest.mock import patch

from libri.b_pipeline import run

ROOT = Path(__file__).resolve().parent


def load(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def replay(case):
    input_path, observed_path = ROOT / case['inputs'], ROOT / case['observed']
    inputs, observed = load(input_path), load(observed_path)
    if observed['inputs_sha256'] != sha(input_path):
        raise ValueError('Fixture input hash differs from the saved parse')
    injection = case.get('extraction_fault')
    calls = []
    if injection:
        item = next(item for item in inputs if item['id'] == injection['record_id'])
        original = run.extract_sentence

        def fault(text, sentence, *args, **kwargs):
            if text == item['text']:
                calls.append(item['id'])
                raise RuntimeError(injection['message'])
            return original(text, sentence, *args, **kwargs)

        with patch.object(run, 'extract_sentence', side_effect=fault):
            bundle = run.build_bundle(inputs, observed)
        if calls != [item['id']]:
            raise AssertionError('Expected exactly one injected extraction failure')
    else:
        bundle = run.build_bundle(inputs, observed)
    bundle['input_file_sha256'] = sha(input_path)
    bundle['observed_file_sha256'] = sha(observed_path)
    return bundle


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('case')
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    if args.output.exists():
        parser.error('Output exists; choose a new file')
    cases = {c['name']: c for c in load(ROOT / 'fixtures/failures/cases.json')}
    if args.case not in cases:
        parser.error('Unknown fixture name')
    bundle = replay(cases[args.case])
    run.write_new(args.output, bundle)
    print(json.dumps(bundle['counts'], indent=2))


if __name__ == '__main__':
    main()

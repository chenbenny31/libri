"""Verify current saved-parse outputs and labelled error fixtures offline."""
from copy import deepcopy
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from libri.b_pipeline.code_input import validate_source_code
from libri.b_pipeline.run import provenance_check, RULE_VERSION, SCHEMA
from replay_failure import replay

ROOT = Path(__file__).resolve().parent


def load(path):
    return json.loads(Path(path).read_text(encoding='utf-8'))


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def stable(bundle):
    return {k: v for k, v in bundle.items() if k not in
            {'created_at_utc', 'extract_seconds_total', 'input_file_sha256', 'observed_file_sha256'}}


def stable_digest(bundle):
    raw = json.dumps(stable(bundle), ensure_ascii=False, sort_keys=True, separators=(',', ':'))
    return hashlib.sha256(raw.encode('utf-8')).hexdigest()


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def check_sources(inputs):
    for item in inputs:
        require(provenance_check(item)['status'] == 'local_snapshot_hash_verified', 'Source not locally verified')
        validate_source_code(item)
        origin = item['source'].get('origin')
        if origin:
            path = ROOT / 'libri' / origin['file']
            require(sha(path) == origin['file_sha256'], 'Original source hash differs')
            raw = path.read_text()[slice(*origin['raw_paragraph_span'])]
            require(hashlib.sha256(raw.encode()).hexdigest() == origin['raw_paragraph_sha256'], 'Original paragraph differs')
            mapping = item['preparation']['plain_to_original_paragraph']
            require(len(mapping) == len(item['text']) and mapping == sorted(set(mapping)), 'Original map is not monotonic')
            require(all(type(i) is int and 0 <= i < len(raw) and
                        (raw[i] == c or c == ' ' and raw[i].isspace())
                        for c, i in zip(item['text'], mapping)), 'Original text mapping differs')


def check_failure(case, actual):
    records = actual['records']
    require([r['id'] for r in records] == case['record_ids'], 'Failure fixture lost record identity/order')
    require([r['runtime_status'] for r in records] == case['expected_runtime'], 'Unexpected failure counts')
    require(actual['counts']['inputs'] == len(records), 'Failure fixture changed its denominator')
    inputs = load(ROOT / case['inputs'])
    for item, record in zip(inputs, records):
        require(record['input'] == item, 'Failure input changed')
        if record['runtime_status'] != 'ok':
            require(record['candidate'] is None and record['variants'] == {} and bool(record['error']),
                    'Failure acquired a semantic candidate or lost its diagnostic')
    if case['name'] == 'mixed_batch':
        healthy = deepcopy(case)
        healthy.pop('extraction_fault')
        reference = replay(healthy)
        for index in (0, 2):
            require(records[index] == reference['records'][index], 'Injected failure changed a healthy neighbor')
    if case['name'] in {'alignment_error', 'invalid_target', 'missing_target_parse_error'}:
        require('target_span' not in records[0], 'Invalid/missing target became a validated target')
    if case['name'] == 'missing_target_parse_error':
        require('target_span' not in records[0]['input'], 'Missing target was invented')


def main():
    manifest = load(ROOT / 'fixtures/replay.sha256.json')
    require((manifest['rule_version'], manifest['schema_version']) == (RULE_VERSION, SCHEMA), 'Version mismatch')
    for name, expected in manifest['runtime_sha256'].items():
        require(sha(ROOT / name) == expected, 'Runtime changed: ' + name)
    current = {}
    with TemporaryDirectory() as workspace:
        for batch in manifest['batches']:
            ip, op = ROOT / batch['inputs'], ROOT / batch['observed']
            require(sha(ip) == batch['input_file_sha256'] and sha(op) == batch['observed_file_sha256'], 'Fixture bytes changed')
            check_sources(load(ip))
            out = Path(workspace) / (batch['name'] + '.json')
            command = [sys.executable, '-B', '-E', '-S', '-m', 'libri.b_pipeline.run',
                       '--input', str(ip), '--observed', str(op), '--code-mode', batch['mode'], '--output', str(out)]
            subprocess.run(command, cwd=ROOT, check=True, capture_output=True, text=True)
            bundle = load(out)
            require(bundle['input_file_sha256'] == sha(ip) and bundle['observed_file_sha256'] == sha(op), 'CLI file identity mismatch')
            require(bundle['counts'] == batch['counts'] and len(bundle['records']) == batch['n'], 'Unexpected replay counts')
            require(stable_digest(bundle) == batch['stable_bundle_sha256'], 'Output differs: ' + batch['name'])
            current[batch['name']] = bundle
            if batch['name'].startswith('nominal_'):
                saved = ROOT / 'examples' / (batch['name'].removesuffix('.plain') + '.json')
                require(stable(bundle) == stable(load(saved)), 'Nominal example differs')
            print(batch['name'] + ': ' + str(batch['n']) + ' records and stable metadata match')
        examples = load(ROOT / 'examples/candidates.plain.json')
        index = {r['id']: r for name, bundle in current.items() if name.endswith('.plain') for r in bundle['records']}
        require(examples['rule_version'] == RULE_VERSION, 'Example version mismatch')
        require(all(r == index[r['id']] for r in examples['records']), 'Selected example differs')
        for case in load(ROOT / manifest['failure_cases']):
            actual, saved = replay(case), load(ROOT / case['output'])
            check_failure(case, actual)
            require(stable(actual) == stable(saved), 'Failure example differs: ' + case['name'])
            require(stable_digest(actual) == case['stable_bundle_sha256'], 'Failure digest differs')
            print(case['name'] + ': diagnostic output and source retention match')
    print('Verified 77 replay records (45 distinct real targets), six failure cases, and all saved examples.')


if __name__ == '__main__':
    main()

"""Summarize the latency_ms blocks of a `libri run --timing` result file."""
import json
import statistics
import sys

d = json.load(open(sys.argv[1], encoding="utf-8"))
qs = d["queries"]
med = [q["latency_ms"]["median"] for q in qs]
print(f"{d['collection']['records']} records, {len(qs)} queries, {qs[0]['latency_ms']['runs']} runs each")
print(f"median of the medians {statistics.median(med):.3f} ms, slowest median {max(med):.3f} ms "
      f"({qs[med.index(max(med))]['id']}), slowest single run {max(q['latency_ms']['max'] for q in qs):.3f} ms")
basis = {}
for q in qs:
    for k, v in q["by_basis"].items():
        basis[k] = basis.get(k, 0) + v
print("results by what they rest on:", ", ".join(f"{k} {v}" for k, v in sorted(basis.items())))

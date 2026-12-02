#!/usr/bin/env python3
"""Turn saved AsciiDoc (Git) and Markdown (Docker docs) sources into candidate sentences.

Run from benchmark/:
    python3 prep/prepare_markup.py sources/markup_sources.json candidates/markup_candidates.jsonl

Same record shape as prepare_man7.py. input.text is one source paragraph rendered as
plain text the way the pilot did it: inline markup removed (`code` -> code,
[text](url) -> text, linkgit:git-x[1] -> git-x(1), **b**/_i_ -> b/i), line wraps
collapsed to single spaces. Each record keeps the raw line range and a SHA-256 of
the raw paragraph so it can be traced back to the saved file.

Skipped: front matter, headings, code/listing blocks, tables, Hugo shortcodes,
include:: lines, and the sections in SKIP_SECTIONS.
"""
import hashlib
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from prepare_man7 import CUE_RE, SECURITY_RE, is_prose, split_sentences  # noqa: E402

SKIP_SECTIONS = {"NAME", "SYNOPSIS", "SEE ALSO", "GIT", "EXAMPLES", "EXAMPLE", "CONFIGURATION",
                 "DISCUSSION", "HOOKS", "ENVIRONMENT VARIABLES", "NOTES", "Next steps", "Examples"}

ADOC_UNDERLINE = re.compile(r"^(=+|-+|~+)$")
FENCE = re.compile(r"^\s*(```+|~~~+|----+|\.\.\.\.+|\|===)\s*[\w+-]*\s*$")


def render(s):
    s = re.sub(r"linkgit:([\w-]+)\[(\d)\]", r"\1(\2)", s)
    s = re.sub(r"!?\[([^\]]*)\]\([^)]*\)", r"\1", s)          # markdown links/images
    s = re.sub(r"<<[^,>]*,\s*([^>]*)>>", r"\1", s)            # adoc xrefs with text
    s = re.sub(r"`\+?([^`]*?)\+?`", r"\1", s)                 # inline code
    s = re.sub(r"\*\*([^*]+)\*\*", r"\1", s)
    s = re.sub(r"(?<![\w*])[*_]([^*_\n]+)[*_](?![\w*])", r"\1", s)
    s = re.sub(r"\{\{[<%].*?[%>]\}\}", "", s)
    return re.sub(r"\s+", " ", s).strip()


def blocks(lines, fmt):
    """Yield (section, option_term, first_line_no, raw_lines) for prose paragraphs."""
    sec, term, para_was_term = None, None, False
    i, n = 0, len(lines)
    if fmt == "md" and lines and lines[0].strip() == "---":
        i = 1
        while i < n and lines[i].strip() != "---":
            i += 1
        i += 1
    para, start = [], None

    def flush():
        nonlocal para, start
        if para:
            out = (sec, term, start, para)
            para, start = [], None
            return out
        return None

    while i < n:
        line = lines[i].rstrip("\n")
        s = line.strip()
        # Setext AsciiDoc heading: TITLE / -----
        if fmt == "adoc" and i + 1 < n and ADOC_UNDERLINE.match(lines[i + 1].strip()) \
                and s and len(lines[i + 1].strip()) == len(s):
            b = flush()
            if b:
                yield b
            sec, term = s, None
            i += 2
            continue
        if re.match(r"^#{1,6} ", s) or re.match(r"^={1,6} ", s):
            b = flush()
            if b:
                yield b
            sec, term = re.sub(r"^[#=]+\s*", "", s), None
            i += 1
            continue
        if FENCE.match(line) or (fmt == "adoc" and s.startswith("[") and s.endswith("]")
                                 and i + 1 < n and FENCE.match(lines[i + 1])):
            b = flush()
            if b:
                yield b
            if not FENCE.match(line):
                i += 1
            close = FENCE.match(lines[i]).group(1)  # "```json" opens, "```" closes
            i += 1
            while i < n and lines[i].strip() != close:
                i += 1
            i += 1
            continue
        if not s or s == "+" or s.startswith(("include::", "{{", "|", "ifdef::", "endif::", "ifndef::")) \
                or re.match(r"^>\s*\[!\w+\]", s) or s == ">":
            b = flush()
            if b:
                yield b
            i += 1
            continue
        if fmt == "adoc" and s.endswith("::"):
            b = flush()
            if b:
                yield b
            t = s[:-2]
            term = t if term is None or not para_was_term else f"{term}, {t}"
            para_was_term = True
            i += 1
            continue
        para_was_term = False
        item = re.match(r"^(\s*)(?:[-*]|\d+\.)\s+", line)
        if item and para:
            b = flush()
            if b:
                yield b
        if start is None:
            start = i + 1
        para.append(line)
        i += 1
    b = flush()
    if b:
        yield b


def main(manifest_path, out_path):
    base = os.path.dirname(manifest_path)
    manifest = json.load(open(manifest_path, encoding="utf-8"))
    n_out = 0
    with open(out_path, "w", encoding="utf-8") as out:
        for doc in manifest["documents"]:
            path = os.path.join(base, doc["file"])
            raw = open(path, "rb").read()
            assert hashlib.sha256(raw).hexdigest() == doc["sha256"], f"{doc['file']}: hash mismatch"
            lines = raw.decode("utf-8").splitlines()
            pi = 0
            for sec, term, start, plines in blocks(lines, doc["format"]):
                if sec in SKIP_SECTIONS:
                    continue
                body = [re.sub(r"^\s*>\s?", "", l) for l in plines]
                body[0] = re.sub(r"^\s*(?:[-*]|\d+\.)\s+", "", body[0])
                text = render(" ".join(body))
                if not is_prose(text):
                    continue
                pi += 1
                raw_para = "\n".join(plines)
                sec_flag = bool(SECURITY_RE.search(text))
                for si, (a, b) in enumerate(split_sentences(text), 1):
                    sent = text[a:b]
                    if len(sent.split()) < 6:
                        continue
                    cues = {k: sorted({m.group(0).lower() for m in r.finditer(sent)})
                            for k, r in CUE_RE.items()}
                    cues = {k: v for k, v in cues.items() if v}
                    flags = (["security_topic"] if sec_flag else []) + \
                            (["inline_code"] if re.search(r"[=/]\S|(?<!\w)--?\w", sent) else [])
                    rec = {
                        "id": f"{doc['id']}-p{pi:03d}-s{si:02d}",
                        "document": doc["id"],
                        "project": doc["project"],
                        "section": sec,
                        "option_term": term,
                        "input": {"text": text, "target_span": [a, b]},
                        "sentence": sent,
                        "cues": cues,
                        "flags": flags,
                        "source": {
                            "file": doc["file"],
                            "raw_lines_inclusive": [start, start + len(plines) - 1],
                            "raw_paragraph_sha256": hashlib.sha256(raw_para.encode("utf-8")).hexdigest(),
                        },
                    }
                    out.write(json.dumps(rec, ensure_ascii=False) + "\n")
                    n_out += 1
    print(f"wrote {n_out} candidate sentences to {out_path}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

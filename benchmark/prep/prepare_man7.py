#!/usr/bin/env python3
"""Turn saved man7.org HTML pages into candidate target sentences.

Run from benchmark/:
    python3 prep/prepare_man7.py sources/linux-man7-2026-12-02 candidates/linux_candidates.jsonl

Nothing is fetched here; the HTML was saved once and is hashed in the source
directory's manifest.json. Output records are *candidates* for selection, not
annotations: each one is a paragraph (input.text) plus one sentence inside it
(input.target_span), with cue words and review flags to help stratified sampling.

input.text is the paragraph with its hard line wraps and indentation collapsed
to single spaces. Spans are [start, end) Unicode code points into that text,
the same convention as SCHEMA.md. The collapse is the only change to the words.
"""
import hashlib
import json
import os
import re
import sys
from html.parser import HTMLParser

SKIP_SECTIONS = {"NAME", "SYNOPSIS", "AUTHOR", "AUTHORS", "REPORTING BUGS", "COPYRIGHT",
                 "SEE ALSO", "COLOPHON", "EXAMPLES", "EXAMPLE", "FILES", "HISTORY",
                 "STANDARDS", "VERSIONS", "BUGS", "NOTES ON THE TEXT"}

# Words worth counting for stratified sampling; matched case-insensitively as whole words.
CUES = {
    "negation": r"not|no|never|cannot|can't|don't|doesn't|won't|neither|nor|none",
    "modality": r"must|may|might|should|shall|can|could|will|need to|needs to|required|recommended",
    "condition": r"if|unless|when|whenever|otherwise|in case|provided that|as long as",
    "exception": r"except|unless|but not|other than",
    "default": r"by default|default|defaults to",
    "exclusive": r"only|just|solely|exclusively",
    "time": r"before|after|until|while|once",
    "purpose": r"in order to|so that",
}
CUE_RE = {k: re.compile(r"\b(?:%s)\b" % v, re.I) for k, v in CUES.items()}

# Paragraphs on these topics are flagged so they can be left out of selection.
SECURITY_RE = re.compile(
    r"capabilit|seccomp|sandbox|selinux|apparmor|smack|privilege|setuid|setgid|"
    r"namespace|\broot\b|password|credential|secret|encrypt|attack|exploit|"
    r"vulnerab|untrusted|\bkill|signal|syscall|system call|protect[A-Z]", re.I)

# "ExecStart=", "ExecStartPre=, ExecStartPost=", "-p, --parents", "--sparse=WHEN"
OPTION_TERM = re.compile(r"^(?:[A-Z][A-Za-z0-9]*=(?:, )?)+$|^-{1,2}[\w-]+(?:[=\[][^ ]*)?(?:, -{1,2}[\w-]+(?:[=\[][^ ]*)?)*$")

ABBREV = re.compile(r"\b(?:e\.g|i\.e|etc|vs|cf|approx|no|Dr|Mr|Ms)\.$", re.I)


class Text(HTMLParser):
    def __init__(self):
        super().__init__()
        self.out, self.skip = [], 0

    def handle_starttag(self, tag, attrs):
        if tag in ("script", "style"):
            self.skip += 1

    def handle_endtag(self, tag):
        if tag in ("script", "style"):
            self.skip -= 1

    def handle_data(self, data):
        if not self.skip:
            self.out.append(data)


def page_text(path):
    p = Text()
    with open(path, encoding="utf-8") as f:
        p.feed(f.read())
    return "".join(p.out)


def colophon(text):
    flat = re.sub(r"\s+", " ", text)
    proj = re.search(r"This page is part of the (.+?) project", flat)
    how = re.search(r"This page was obtained from (.+?) on (\d{4}-\d{2}-\d{2})", flat)
    commit = re.search(r"most recent commit that was found in the repository was (\d{4}-\d{2}-\d{2})", flat)
    footer = None
    for line in text.splitlines():
        if re.search(r"\S\s{3,}\S.*\s{3,}\S+\(\d\w*\)\s*$", line) and not line.startswith(" "):
            footer = re.sub(r"\s{2,}", " | ", line.strip())
    return {
        "project": proj.group(1) if proj else None,
        "obtained_from": how.group(1) if how else None,
        "obtained_on": how.group(2) if how else None,
        "upstream_latest_commit_date": commit.group(1) if commit else None,
        "footer": footer,
    }


def sections(text):
    """Yield (section, paragraph lines) for the man page body."""
    sec = None
    para = []
    for line in text.splitlines():
        m = re.match(r"^([A-Z][A-Z0-9 ,/&-]+?)\s+top\s*$", line)
        if m:
            if para:
                yield sec, para
            sec, para = m.group(1).strip(), []
            continue
        if sec is None:
            continue
        if not line.strip():
            if para:
                yield sec, para
            para = []
        else:
            para.append(line)
    if para:
        yield sec, para


def split_sentences(s):
    spans, start = [], 0
    # Split after . ! ? followed by whitespace, whatever comes next: technical sentences often
    # start with a lowercase command ("git rm will ...") or an option ("--label-base only ...").
    # Not after a lone mark ("suffixed with ? and") or an ellipsis ("Limit*=, ... options").
    for m in re.finditer(r"(?<![\s.])[.!?](?=\s+\S|\s*$)", s):
        end = m.end()
        if ABBREV.search(s[start:end]):
            continue
        piece = s[start:end]
        lead = len(piece) - len(piece.lstrip(" \u2022"))
        spans.append([start + lead, end])
        start = end
    return spans


def is_prose(p):
    words = p.split()
    if len(words) < 8 or not re.search(r"[.!?:)]$", p):
        return False
    alpha = sum(bool(re.match(r"^[A-Za-z][a-z'-]*[,.;:)]?$", w)) for w in words)
    return alpha / len(words) >= 0.6


def main(src_dir, out_path):
    manifest = json.load(open(os.path.join(src_dir, "manifest.json"), encoding="utf-8"))
    n_out = 0
    with open(out_path, "w", encoding="utf-8") as out:
        for doc in manifest["documents"]:
            path = os.path.join(src_dir, doc["file"])
            digest = hashlib.sha256(open(path, "rb").read()).hexdigest()
            assert digest == doc["sha256"], f"{doc['file']}: hash mismatch"
            text = page_text(path)
            term = None
            pi = 0
            last_sec = None
            for sec, lines in sections(text):
                if sec != last_sec:
                    term, term_indent, last_sec = None, 0, sec
                if sec in SKIP_SECTIONS:
                    continue
                # An option name ("ExecStart=", "-f, --force") sits on its own line, less
                # indented than the description below it; keep it as context, not as text.
                head = lines[0].strip()
                indent = lambda l: len(l) - len(l.lstrip())
                if OPTION_TERM.match(head) and (len(lines) == 1 or indent(lines[1]) > indent(lines[0])):
                    term, term_indent, lines = head, indent(lines[0]), lines[1:]
                    if not lines:
                        continue
                elif term is not None and indent(lines[0]) <= term_indent:
                    term = None  # back at the option list's own level: description ended
                para = re.sub(r"\s+", " ", " ".join(lines)).strip()
                if not is_prose(para):
                    continue
                pi += 1
                sec_flag = bool(SECURITY_RE.search(para) or (term and SECURITY_RE.search(term)))
                for si, (a, b) in enumerate(split_sentences(para), 1):
                    sent = para[a:b]
                    if len(sent.split()) < 6:
                        continue
                    cues = {k: sorted({m.group(0).lower() for m in r.finditer(sent)})
                            for k, r in CUE_RE.items()}
                    cues = {k: v for k, v in cues.items() if v}
                    flags = []
                    if sec_flag:
                        flags.append("security_topic")
                    if re.search(r"[=/]\S|--?\w", sent):
                        flags.append("inline_code")
                    rec = {
                        "id": f"{doc['id']}-p{pi:03d}-s{si:02d}",
                        "document": doc["id"],
                        "project": doc["project"],
                        "section": sec,
                        "option_term": term,
                        "input": {"text": para, "target_span": [a, b]},
                        "sentence": sent,
                        "cues": cues,
                        "flags": flags,
                    }
                    out.write(json.dumps(rec, ensure_ascii=False) + "\n")
                    n_out += 1
    print(f"wrote {n_out} candidate sentences to {out_path}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])

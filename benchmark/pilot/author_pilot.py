#!/usr/bin/env python3
"""Author the 14 pilot annotations with snippets; offsets are resolved, never hand-counted.
Run from benchmark/: python3 pilot/author_pilot.py  -> pilot/pilot.jsonl"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
INPUTS = {r["id"]: r for r in json.load(open(os.path.join(HERE, "inputs.json")))}
CTX = {}


def S(snip, within=None, n=0):
    text, (a, b) = CTX["text"], CTX["target"]
    lo, hi = a, b
    if within:
        i = text.find(within, a, b)
        assert i >= 0, f"{CTX['id']}: within {within!r} not found"
        lo, hi = i, i + len(within)
    pos = lo - 1
    for _ in range(n + 1):
        pos = text.find(snip, pos + 1, hi)
        assert pos >= 0, f"{CTX['id']}: {snip!r} #{n} not found"
    return {"text": snip, "span": [pos, pos + len(snip)]}


def R(role, s, label=None, **kw):
    d = {"role": role, **s, **kw}
    if label:
        d["label"] = label
    return d


def X(id, kind, cue, required, subtype=None, target=None, clause=None, clauses=None,
      connective=None, holder=None, note=None):
    d = {"id": id, "kind": kind, "cue": cue if cue is not None else {"implicit": True}}
    if subtype:
        d["subtype"] = subtype
    if target:
        d["target"] = target
    if clause:
        d["clause"] = clause
    if clauses:
        d["clauses"] = clauses
        d["connective"] = connective
    if holder:
        d["holder"] = holder
    if note:
        d["note"] = note
    d["required"] = required
    return d


def C(id, kind, pred, roles=(), restr=(), order=None, asserted=True, **kw):
    d = {"id": id, "kind": kind,
         "predicate": pred if "text" in pred or "elided_from" in pred else pred,
         "roles": list(roles), "restrictions": list(restr),
         "asserted": asserted, "evidence": list(CTX["target"])}
    if order:
        d["scope_order"] = order
    d.update(kw)
    return d


def build(id, make):
    r = INPUTS[id]
    CTX.update(id=id, text=r["text"], target=r["target_span"])
    claims = make()
    return {"id": id, "split": "pilot", "document": r["document_group"], "source": r["source"],
            "input": {"text": r["text"], "target_span": r["target_span"]},
            "claims": claims,
            "annotation": {"model": "hand-authored (schema pilot)", "prompt_sha256": None, "run_id": "pilot-v0.2"},
            "review": {"status": "accepted", "reviewer": "Avery", "edits": []}}


def r01():
    return [C("c1", "event", S("add", n=1),
              [R("actor", S("The git add command")), R("theme", S("ignored files"))],
              [X("r1", "negation", S("not"), True),
               X("r2", "modality", S("will"), False, subtype="prediction"),
               X("r3", "default", S("by default"), True)], order=["r3", "r2", "r1"])]


def r02():
    return [C("c1", "event", S("takes effect"), [R("theme", S("A restart policy"))],
              [X("r1", "exclusive", S("only"), True, target="restriction:r2"),
               X("r2", "time", S("after"), True, subtype="after", clause="c2")], order=["r1", "r2"]),
            C("c2", "event", S("starts"), [R("theme", S("a container"))],
              [X("r1", "manner", S("successfully"), True)], asserted=False)]


def r03():
    return [C("c1", "event", S("fail"), [R("actor", S("git add")),
                                          R("other", S("a list of ignored files"), label="with")],
              [X("r1", "condition", S("If"), True, clause="c2"),
               X("r2", "modality", S("will"), False, subtype="prediction")], order=["r1", "r2"]),
            C("c2", "event", S("specify"), [R("actor", S("you")),
                                            R("theme", S("the exact filename of an ignored file"))],
              asserted=False)]


def r04():
    return [C("c1", "event", S("used"), [R("theme", S("The git status command"))],
              [X("r1", "modality", S("can"), True, subtype="possibility"),
               X("r2", "purpose", S("to"), True, clause="c2")], voice="passive", order=["r1", "r2"]),
            C("c2", "event", S("obtain"),
              [R("theme", S("a summary of which files have changes that are staged for the next commit"))],
              asserted=False,
              unannotated=[S("which files have changes that are staged for the next commit")])]


def r05():
    return [C("c1", "event", S("ignored"), [R("theme", S("the restart policy"))],
              [X("r1", "condition", S("If"), True, clause="c2"),
               X("r2", "time", S("until"), True, subtype="until", clauses=["c3", "c4"], connective="or")],
              voice="passive"),
            C("c2", "event", S("stop"), [R("actor", S("you")), R("theme", S("a container"))],
              [X("r1", "manner", S("manually"), True)], asserted=False),
            C("c3", "event", S("restarts"), [R("theme", S("the Docker daemon"))], asserted=False),
            C("c4", "event", S("restarted"), [R("theme", S("the container"))],
              [X("r1", "manner", S("manually", n=1), True)], voice="passive", asserted=False)]


def r06():
    return [C("c1", "event", S("restarts"),
              [R("actor", S("Docker")), R("theme", S("the container"))],
              [X("r1", "condition", [S("if", n=0), S("if", n=1)], True, clauses=["c2", "c3"], connective="or")]),
            C("c2", "event", S("exits"), [R("actor", S("it", within="it exits"), reference="the container")],
              asserted=False),
            C("c3", "event", S("restarts", n=1), [R("theme", S("the daemon"))], asserted=False),
            C("c4", "event", {"elided_from": "c1"},
              [R("actor", S("Docker"), shared_from="c1"), R("theme", S("the container"), shared_from="c1")],
              [X("r1", "negation", S("not"), True),
               X("r2", "condition", S("if", n=2), True, clause="c5")], order=["r1", "r2"]),
            C("c5", "event", S("stopped"), [R("actor", S("you")), R("theme", S("the container", n=1))],
              [X("r1", "manner", S("yourself"), True)], asserted=False)]


def r07():
    return [C("c1", "event", S("commit", n=1),
              [R("actor", S("it", within="it will"), reference="git commit"), R("theme", S("staged changes"))],
              [X("r1", "condition", S("When"), True, clause="c2"),
               X("r2", "modality", S("will"), False, subtype="prediction"),
               X("r3", "exclusive", S("only"), True, target="role:theme")]),
            C("c2", "event", S("run"), [R("actor", S("you")), R("theme", S("git commit"))],
              [X("r1", "manner", S("without any other arguments"), True)], asserted=False)]


def r08():
    return [C("c1", "event", S("adds"), [R("actor", S("It")),
                                         R("theme", S("the content of the specified file(s)"))],
              [X("r1", "exclusive", S("only"), True, target="restriction:r2"),
               X("r2", "time", S("at"), True, subtype="at", clause="c2")]),
            C("c2", "event", S("run"), [R("theme", S("the add command"))], voice="passive", asserted=False),
            C("c3", "event", S("run", n=1), [R("actor", S("you")), R("theme", S("git add"))],
              [X("r1", "modality", S("must"), True, subtype="obligation"),
               X("r2", "condition", S("if", within="if you want"), True, clause="c4"),
               X("r3", "other", S("again"), True, subtype="iterative"),
               X("r4", "purpose", S("to", within="to add"), True, clause="c5")], order=["r2", "r1"]),
            C("c4", "state", S("want"), [R("actor", S("you")),
                                         R("theme", S("subsequent changes included in the next commit"))],
              asserted=False),
            C("c5", "event", S("add", within="to add the new content"),
              [R("actor", S("you"), shared_from="c3", implicit=True),
               R("theme", S("the new content")), R("other", S("the index"), label="to")], asserted=False)]


def r09():
    return [C("c1", "event", S("use"), [R("actor", S("you")), R("theme", S("restart policies"))],
              [X("r1", "modality", S("recommends"), True, subtype="recommendation", holder=S("Docker"))]),
            C("c2", "event", S("using"), [R("actor", S("you"), implicit=True),
                                          R("theme", S("process managers"))],
              [X("r1", "modality", S("recommends"), True, subtype="recommendation", holder=S("Docker"),
                 note="matrix verb scopes over both coordinated complements"),
               X("r2", "negation", S("avoid"), True, subtype="lexical", note="avoid + gerund"),
               X("r3", "purpose", S("to"), True, clause="c3")], order=["r1", "r2"]),
            C("c3", "event", S("start", within="to start"), [R("theme", S("containers"))], asserted=False)]


def r10():
    return [C("c1", "event", S("keep"), [R("actor", S("you")), R("theme", S("your containers")),
                                         R("other", S("running"), label="result_state")],
              [X("r1", "modality", S("lets"), True, subtype="permission"),
               X("r2", "condition", S("Using"), True, clause="c2", note="gerund subject = enabling condition"),
               X("r3", "time", S("during a Docker upgrade"), True, subtype="during"),
               X("r4", "concession", S("though"), True, clause="c3")], order=["r2", "r1"]),
            C("c2", "event", S("Using"), [R("theme", S("--live-restore"))], asserted=False),
            C("c3", "event", S("interrupted"), [R("theme", S("networking and user input"))],
              voice="passive", asserted=True)]


def r11():
    return [C("c1", "event", S("remove"),
              [R("actor", S("git rm")), R("theme", S("a file")),
               R("source", S("your working directory"))],
              [X("r1", "modality", S("will"), False, subtype="prediction"),
               X("r2", "negation", S("not"), True),
               X("r3", "exclusive", S("just"), True, target="role:source")], order=["r1", "r2", "r3"])]


def r12():
    return [C("c1", "event", S("keep"), [R("actor", S("you")), R("theme", S("containers")),
                                         R("other", S("running"), label="result_state")],
              [X("r1", "modality", S("allows"), True, subtype="permission"),
               X("r2", "other", S("across Docker daemon updates"), True, subtype="circumstance")]),
            C("c2", "event", S("supported"), [R("theme", S("Live restore"), shared_from="c1")],
              [X("r1", "exclusive", S("only"), True, target="restriction:r2"),
               X("r2", "condition", S("when"), True, clause="c3")], voice="passive"),
            C("c3", "event", S("installing"), [R("theme", S("patch releases (YY.MM.x)"))], asserted=False),
            C("c4", "event", {"elided_from": "c2"}, [R("theme", S("Live restore"), shared_from="c1")],
              [X("r1", "negation", S("not"), True),
               X("r2", "other", S("for major (YY.MM) daemon upgrades"), True, subtype="applicability")],
              order=["r1", "r2"], voice="passive")]


def r13():
    return [C("c1", "event", S("restore"), [R("actor", S("the daemon")),
                                            R("theme", S("its connection to the containers"))],
              [X("r1", "condition", S("If"), True, clause="c2"),
               X("r2", "modality", S("may"), True, subtype="possibility"),
               X("r3", "negation", S("not"), True)], order=["r1", "r2", "r3"],
              ambiguity=["modal_negation_order: possibly-not (chosen) vs not-permitted"]),
            C("c2", "event", S("skip"), [R("actor", S("you")), R("theme", S("releases"))],
              [X("r1", "time", S("during an upgrade"), True, subtype="during")], asserted=False)]


def r14():
    # SCHEMA v0.3 rule 11: an imperative describing an option (--dry-run) is not a directive;
    # the implicit actor is the command, which has no span in the sentence.
    return [C("c1", "event", S("remove"), [R("theme", S("any file(s)"))],
              [X("r1", "negation", S("n't"), True),
               X("r2", "other", S("actually"), False, subtype="emphasis")], order=["r1"],
              note="option description (--dry-run): implicit actor is git rm, not the reader")]


ORDER = [("git-add-default-001", r01), ("docker-restart-prerequisite-001", r02),
         ("git-add-ignored-filename-002", r03), ("git-status-passive-003", r04),
         ("docker-manual-stop-002", r05), ("docker-restart-exception-004", r06),
         ("git-probe-commit-staged-003", r07), ("git-probe-subsequent-changes-006", r08),
         ("docker-probe-recommends-002", r09), ("docker-probe-upgrade-caveat-004", r10),
         ("nr-git-not-worktree-only-02", r11), ("nr-docker-patch-only-11", r12),
         ("nr-docker-skip-releases-12", r13), ("nr-git-dry-run-04", r14)]

if __name__ == "__main__":
    out = os.path.join(HERE, "pilot.jsonl")
    with open(out, "w") as f:
        for i, fn in ORDER:
            f.write(json.dumps(build(i, fn), ensure_ascii=False) + "\n")
    print("wrote", out)

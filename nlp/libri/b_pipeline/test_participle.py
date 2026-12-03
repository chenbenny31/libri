"""Nominal participle boundaries on saved and explicitly synthetic parses."""
from copy import deepcopy
import json
from pathlib import Path
import unittest

from .extract import extract_sentence
from .run import validate_candidate


def tree(nodes):
    """Synthetic nodes include explicit morphology and symbolic head names."""
    ids = {node[0]: i for i, node in enumerate(nodes, 1)}
    text = ' '.join(node[1] for node in nodes)
    words, offset = [], 0
    for node in nodes:
        end = offset + len(node[1])
        words.append({'id': ids[node[0]], 'text': node[1], 'lemma': node[2],
                      'upos': node[3], 'head': ids.get(node[4], 0), 'deprel': node[5],
                      'start_char': offset, 'end_char': end,
                      'feats': node[6] if len(node) > 6 else None,
                      'xpos': node[7] if len(node) > 7 else None})
        offset = end + 1
    return text, {'sentence_id': 1, 'text': text, 'words': words}


def omit_aligned_word(evidence, text, sentence, word_id):
    value = deepcopy(evidence)
    value['word_ids'] = [i for i in value['word_ids'] if i != word_id]
    words = {word['id']: word for word in sentence['words']}
    spans = []
    for wid in value['word_ids']:
        start, end = words[wid]['start_char'], words[wid]['end_char']
        if spans and (start <= spans[-1][1] or text[spans[-1][1]:start].isspace()):
            spans[-1][1] = max(end, spans[-1][1])
        else:
            spans.append([start, end])
    value['spans'] = spans
    value['text'] = ' '.join(text[start:end] for start, end in spans)
    return value


def nominal(surface='preferred', xpos='VBN', placement='predicate', modal=None, negated=False):
    modifier = ('modifier', surface, 'prefer' if surface == 'preferred' else 'run',
                'VERB', placement, 'amod', 'VerbForm=Part', xpos)
    nodes = [('the', 'The', 'the', 'DET', 'subject', 'det')]
    if placement == 'subject':
        nodes.append(modifier)
    nodes.append(('subject', 'service', 'service', 'NOUN', 'predicate', 'nsubj'))
    if modal:
        nodes.append(('modal', modal, modal, 'AUX', 'predicate', 'aux'))
    if modal and negated:
        nodes.append(('not', 'not', 'not', 'PART', 'predicate', 'advmod'))
    nodes.append(('cop', 'be' if modal else 'is', 'be', 'AUX', 'predicate', 'cop'))
    if negated and not modal:
        nodes.append(('not', 'not', 'not', 'PART', 'predicate', 'advmod'))
    nodes.append(('article', 'a', 'a', 'DET', 'predicate', 'det'))
    if placement != 'subject':
        nodes.append(modifier)
    if placement == 'compound':
        nodes.append(('compound', 'worker', 'worker', 'NOUN', 'predicate', 'compound'))
    nodes.extend([('predicate', 'process', 'process', 'NOUN', None, 'root'),
                  ('dot', '.', '.', 'PUNCT', 'predicate', 'punct')])
    return nodes


class ParticipleModifierTests(unittest.TestCase):
    def check(self, nodes):
        text, sentence = tree(nodes)
        candidate = extract_sentence(text, sentence)
        validate_candidate(text, candidate, sentence)
        return text, sentence, candidate

    def reject(self, nodes):
        _, _, candidate = self.check(nodes)
        self.assertEqual(candidate['status'], 'unsupported')
        self.assertEqual(candidate['frames'], [])
        self.assertIsNone(candidate['candidate_structure'])

    def test_saved_pip_description_keeps_complete_nominal_predicate(self):
        fixture = json.loads((Path(__file__).resolve().parent / 'fixtures/pip_nominal_parse.json').read_text())
        candidate = extract_sentence(fixture['text'], fixture['sentence'])
        validate_candidate(fixture['text'], candidate, fixture['sentence'])
        self.assertEqual(candidate['status'], 'pattern_covered')
        frame, = candidate['frames']
        self.assertEqual((frame['kind'], frame['voice']), ('state', 'not_applicable'))
        self.assertEqual(frame['predicate']['text'], 'the preferred installer program')
        self.assertEqual(frame['predicate']['lemma'], 'program')
        self.assertEqual([(r['role'], r['phrase']['text']) for r in frame['roles']], [('subject', 'pip')])
        self.assertFalse(frame['is_independent_assertion'])

    def test_leaf_past_and_present_participles_remain_inside_predicate(self):
        for surface, tag in [('preferred', 'VBN'), ('running', 'VBG')]:
            with self.subTest(surface=surface):
                _, _, candidate = self.check(nominal(surface, tag))
                frame, = candidate['frames']
                self.assertEqual(frame['kind'], 'state')
                self.assertEqual(frame['predicate']['text'], f'a {surface} process')
                self.assertEqual(frame['predicate']['lemma'], 'process')
                self.assertEqual(candidate['status'], 'pattern_covered')
                self.assertEqual([r['role'] for r in frame['roles']], ['subject'])

    def test_subject_participle_is_preserved_without_an_extra_action(self):
        _, _, candidate = self.check(nominal(placement='subject'))
        frame, = candidate['frames']
        self.assertEqual(frame['predicate']['text'], 'a process')
        self.assertEqual(frame['roles'][0]['phrase']['text'], 'preferred service')
        self.assertEqual(frame['roles'][0]['role'], 'subject')
        self.assertEqual(candidate['status'], 'pattern_covered')

    def test_compound_internal_participle_is_not_dropped(self):
        _, _, candidate = self.check(nominal(placement='compound'))
        frame, = candidate['frames']
        self.assertEqual(frame['predicate']['text'], 'a preferred worker process')
        self.assertEqual(candidate['status'], 'pattern_covered')

    def test_modifier_does_not_change_main_modal_or_negative_scope(self):
        for modal, negated, expected in [
            (None, True, {'kind': 'negation', 'child': {'kind': 'frame', 'frame': 'f1'}}),
            ('should', False, {'kind': 'modal', 'force': 'weak_necessity',
                               'child': {'kind': 'frame', 'frame': 'f1'}}),
            ('must', True, {'kind': 'modal', 'force': 'necessity',
                            'child': {'kind': 'negation', 'child': {'kind': 'frame', 'frame': 'f1'}}}),
        ]:
            with self.subTest(modal=modal, negated=negated):
                _, _, candidate = self.check(nominal(modal=modal, negated=negated))
                self.assertEqual(candidate['candidate_structure'], expected)
                self.assertEqual(candidate['frames'][0]['predicate']['text'], 'a preferred process')
                self.assertFalse(candidate['frames'][0]['is_independent_assertion'])

    def test_missing_or_nonparticipial_morphology_is_not_guessed(self):
        for feats, tag in [(None, 'VBN'), ('VerbForm=Fin', 'VBN'), ('VerbForm=Inf', 'VB'),
                           ('VerbForm=Ger', 'VBG'),
                           ('VerbForm=Part', 'VBD'), ('VerbForm=Part', 'VB'),
                           ('VerbForm=Part', None)]:
            with self.subTest(feats=feats, xpos=tag):
                nodes = nominal()
                nodes = [(*n[:6], feats, tag) if n[0] == 'modifier' else n for n in nodes]
                self.reject(nodes)

    def test_verbal_clause_or_compound_attachment_is_not_an_adjective(self):
        for relation in ('acl', 'acl:relcl', 'advcl', 'compound', 'dep'):
            with self.subTest(relation=relation):
                nodes = nominal()
                nodes = [(*n[:5], relation, *n[6:]) if n[0] == 'modifier' else n for n in nodes]
                self.reject(nodes)

    def test_postnominal_participle_is_not_admitted_by_the_prefix_rule(self):
        for placement in ('subject', 'predicate', 'compound'):
            with self.subTest(placement=placement):
                nodes = nominal(placement=placement)
                modifier = next(n for n in nodes if n[0] == 'modifier')
                nodes = [n for n in nodes if n[0] != 'modifier']
                noun = next(i for i, n in enumerate(nodes) if n[0] == placement)
                nodes.insert(noun + 1, modifier)
                self.reject(nodes)

    def test_participle_dependents_cannot_disappear_into_a_short_phrase(self):
        for placement in ('subject', 'predicate', 'compound'):
            for relation, surface, pos in [('obj', 'files', 'NOUN'), ('obl', 'users', 'NOUN'),
                                           ('advmod', 'recently', 'ADV'), ('advmod', 'not', 'PART'),
                                           ('aux', 'being', 'AUX'), ('conj', 'selected', 'VERB'),
                                           ('acl', 'installed', 'VERB')]:
                with self.subTest(placement=placement, relation=relation, surface=surface):
                    self.reject(nominal(placement=placement) +
                                [('dependent', surface, surface, pos, 'modifier', relation)])

    def test_relative_clause_still_prevents_a_closed_nominal_state(self):
        self.reject(nominal() + [
            ('that', 'that', 'that', 'PRON', 'works', 'nsubj'),
            ('works', 'works', 'work', 'VERB', 'predicate', 'acl:relcl', 'VerbForm=Fin', 'VBZ')])

    def test_passive_root_is_not_reclassified_by_the_modifier_rule(self):
        _, _, candidate = self.check([
            ('files', 'Files', 'file', 'NOUN', 'archived', 'nsubj:pass'),
            ('are', 'are', 'be', 'AUX', 'archived', 'aux:pass'),
            ('archived', 'archived', 'archive', 'VERB', None, 'root', 'VerbForm=Part', 'VBN'),
            ('dot', '.', '.', 'PUNCT', 'archived', 'punct')])
        frame, = candidate['frames']
        self.assertEqual((frame['kind'], frame['voice']), ('event', 'passive'))
        self.assertEqual(frame['predicate']['text'], 'archived')

    def test_adjective_modifier_support_does_not_require_verbal_morphology(self):
        nodes = nominal()
        nodes = [(n[0], 'local', 'local', 'ADJ', *n[4:6]) if n[0] == 'modifier' else n for n in nodes]
        _, _, candidate = self.check(nodes)
        self.assertEqual(candidate['frames'][0]['predicate']['text'], 'a local process')
        self.assertEqual(candidate['status'], 'pattern_covered')

    def test_validator_rejects_aligned_participle_deletion(self):
        for placement in ('predicate', 'compound', 'subject'):
            with self.subTest(placement=placement):
                text, sentence, candidate = self.check(nominal(placement=placement))
                bad = deepcopy(candidate)
                wid = next(w['id'] for w in sentence['words'] if w['text'] == 'preferred')
                frame = bad['frames'][0]
                if placement == 'subject':
                    frame['roles'][0]['phrase'] = omit_aligned_word(frame['roles'][0]['phrase'], text, sentence, wid)
                else:
                    frame['predicate'] = omit_aligned_word(frame['predicate'], text, sentence, wid)
                with self.assertRaises(ValueError):
                    validate_candidate(text, bad, sentence)


if __name__ == '__main__':
    unittest.main()

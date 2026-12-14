"""Flags likely problems in the 4,000-word list. Usage: python3 scripts/check_words.py web/src/top4000.json"""
import json, re, sys, collections
rows = json.load(open(sys.argv[1], encoding='utf-8'))
MARKS = re.compile('[֑-ׇ]')
def strip(s): return MARKS.sub('', s)
def key(s): return re.sub(r'[^א-ת ]', '', strip(s).replace('־', ' ')).strip()
JUNK = re.compile(r"\b(alternative|form of|plural of|construct|inflection|spelling|misspelling|abbreviation|initialism|obsolete|archaic|biblical|dated|romanization|letter of|name of the letter|given name|surname|feminine of|masculine of|singular of|clipping|acronym|defective)\b", re.I)
flags = collections.defaultdict(list)
seen = {}
for i, r in enumerate(rows, 1):
    he, plain, tr, en, notes, pos = r[:6]
    exs = r[6] if len(r) > 6 else []
    sp = plain or strip(he)
    if plain and strip(he) == plain: flags['plain same as stripped'].append(i)
    if not MARKS.search(he) and len(strip(he)) > 1: flags['no niqqud'].append(i)
    if not tr: flags['no transliteration'].append(i)
    if not en.strip(): flags['no meaning'].append(i)
    if JUNK.search(en) or JUNK.search(notes): flags['dictionary leftovers'].append(i)
    parts = [p.strip().lower() for p in re.split(r'[;,]', re.sub(r'\([^)]*\)', '', en)) if p.strip()]
    if len(parts) != len(set(parts)): flags['repeated meaning'].append(i)
    if pos == 'verb' and not en.startswith('to '): flags['verb not "to ..."'].append(i)
    if pos != 'verb' and re.match(r'^to [a-z]', en) and pos not in ('prep',): flags['"to ..." but not a verb'].append(i)
    if len(en) > 70: flags['long meaning'].append(i)
    if re.search(r'[A-Z]{2,}|\b[A-Z][a-z]+ [A-Z][a-z]+', en): flags['capitals'].append(i)
    k = key(sp)
    if k in seen: flags['same spelling as an earlier word'].append((i, seen[k]))
    else: seen[k] = i
    if exs:
        forms = {key(sp)} | {key(e[2]) for e in exs if len(e) > 2 and e[2]}
        bad = [e for e in exs if not any(f and f in key(e[0]) for f in forms)]
        if bad: flags['example without the word'].append(i)
    else:
        flags['no example'].append(i)
    if pos == '' : flags['no part of speech'].append(i)
for k, v in sorted(flags.items(), key=lambda x: -len(x[1])):
    print(f"{len(v):5d}  {k}: {v[:25]}")

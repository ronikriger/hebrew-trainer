"""Writes tests/fixtures/scenario.json: 40 days of answers that both engines replay.

Run from rust/hebrew-core: python3 tests/make_scenario.py
"""
import json, random

rng = random.Random(4000)
t0 = 1_765_000_000  # 6 Dec 2025, UTC
DAY = 86_400
kinds = ["recognize", "trueFalse", "listen", "pickHebrew", "build", "type", "speak", "context", "read", "sentence", None]
steps = []
for r in range(31, 41):
    steps.append({"op": "knew", "id": f"t{r}", "t": t0 + r})
for r in range(41, 46):
    steps.append({"op": "toLearn", "id": f"t{r}"})
for day in range(40):
    started = min(30, 6 + day)
    times = sorted(rng.sample(range(7 * 3600, 23 * 3600), 25))
    for sec in times:
        r = rng.randint(1, started)
        grade = rng.choices([1, 2, 3, 4], [2, 2, 6, 1])[0]
        steps.append({
            "op": "review", "id": f"t{r}", "t": t0 + day * DAY + sec + rng.random(),
            "grade": grade, "correct": grade > 1, "kind": rng.choice(kinds),
            "hinted": rng.random() < 0.08, "use": rng.random() < 0.05,
            "seconds": round(rng.uniform(1, 12), 2),
        })
    # Now and then a word you "knew" gets missed.
    if day in (12, 25):
        steps.append({"op": "review", "id": f"t{31 + day % 7}", "t": t0 + day * DAY + 80_000, "grade": 1,
                      "correct": False, "kind": "recognize", "hinted": False, "use": False, "seconds": 3.0})
with open("tests/fixtures/scenario.json", "w") as f:
    f.write('{"t0": %d, "steps": [\n' % t0)
    f.write(",\n".join(json.dumps(s, separators=(",", ":")) for s in steps))
    f.write("\n]}\n")
print(len(steps), "steps")

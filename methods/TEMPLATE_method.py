"""methods/TEMPLATE_method.py -- the template of a user-added PYTHON method (task 13 part D3; v2 rule 8).

Copy this file to methods/<your_method>.py and change ID, LABEL, DECLARES and the two functions. A Python user writes
these two functions and never a line of R: the workbench calls them through reticulate (R/plugins.R), with the
project's Python environment (.venv in the project folder, made with `uv venv`; without Python the plugin shows as
"not available", not as an error). On load the method is fitted and predicted on the synthetic fixture; a method
that fails shows as "invalid: <reason>".

    fit(texts, labels, cfg) -> model        texts, labels: lists of the TRAIN core; cfg: a dict of project settings.
    predict(model, texts, top_k) -> dict    the output contract as lists: {"doc": [...], "code": [...],
                                            "score": [...], "rank": [...]}; doc = the 0-based position in texts,
                                            rank 1..k per document, score non-increasing, code a class or None.
NEEDS_LABELS: True when fit uses labels. DECLARES["packages"]: the Python packages used (checked on load).
Never read dev or test data inside a method.

WHAT THE VALIDATION CHECKS: the fixture validates the CONTRACT (the attributes, the packages, the output, two edge
cases: a class without words must not win the records, a text without known words must be answered) -- not whether
the method is right on real data. Your first dev run (scripts/13b_design_dev.R) is the real check.

This template is a working method with the standard library only: multinomial naive Bayes on lower-cased words.
"""
import math
import re
from collections import Counter, defaultdict

ID = "template_nb_py"
LABEL = "Template: naive Bayes on words (Python plugin)"
NEEDS_LABELS = True
DECLARES = {"packages": []}


def _words(text):
    return [w for w in re.split(r"\s+", re.sub(r"[^\w\s]+", " ", str(text).lower())) if w]


def fit(texts, labels, cfg):
    counts = defaultdict(Counter)
    for t, y in zip(texts, labels):
        counts[y].update(_words(t))
    vocab = set(w for c in counts.values() for w in c)
    prior = Counter(labels)
    n = len(labels)
    return {"counts": counts, "totals": {k: sum(c.values()) for k, c in counts.items()}, "V": len(vocab),
            "prior": {k: math.log(v / n) for k, v in prior.items()}, "classes": sorted(prior)}


def predict(model, texts, top_k=10):
    out = {"doc": [], "code": [], "score": [], "rank": []}
    for i, t in enumerate(texts):
        ws = _words(t)
        s = {k: model["prior"][k] + sum(math.log((model["counts"][k][w] + 1) / (model["totals"][k] + model["V"])) for w in ws)
             for k in model["classes"]}
        m = max(s.values())
        p = {k: math.exp(v - m) for k, v in s.items()}
        z = sum(p.values())
        ranked = sorted(model["classes"], key=lambda k: (-p[k], k))[:int(top_k)]
        for r, k in enumerate(ranked, start=1):
            out["doc"].append(i); out["code"].append(k); out["score"].append(p[k] / z); out["rank"].append(r)
    return out

"""Training-only ablation; no writes, no access to held-out image contents.

uv run --no-project --with scikit-learn==1.10.0 --with pillow==13.0.0 tools/validate_classifier.py DATASET_DIR
Use dart run tool/evaluate.dart for actual embedded-model results, not these
Python estimates (different JPEG decoders, unrounded thresholds and votes).
"""
import base64
import gzip
import hashlib
import json
from pathlib import Path
import re
import sys

import numpy as np
from PIL import Image
from sklearn.ensemble import ExtraTreesClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.preprocessing import StandardScaler
from sklearn.model_selection import StratifiedGroupKFold


def features(grid):
    # Batched version of tools/train.py. Rows correspond to independent views.
    out = []
    for m in (0, 12, 24):
        z = grid[:, m:64-m, m:64-m]
        r, g, b = z.transpose(3, 0, 1, 2)
        gray = (r + g + b) / 3
        for v in (r, g, b, r-g, g-b, r-b, z.max(3)-z.min(3), gray,
                  abs(np.diff(gray, axis=1)), abs(np.diff(gray, axis=2))):
            out.extend([v.mean((1, 2)), v.std((1, 2)),
                        *np.percentile(v, [10, 50, 90], axis=(1, 2))])
    return np.asarray(out).T


def training_set(root):
    rows, labels, groups = [], [], []
    for path in sorted(root.rglob('*.jpg')):
        match = re.fullmatch('(glass|plastic|metal|paper|cardboard|trash)([0-9]+)', path.stem)
        if not match or int(match[2]) % 5 == 1:
            continue
        with Image.open(path) as image:
            rgb = np.asarray(image.convert('RGB'), dtype=float)
        height, width = rgb.shape[:2]
        grid = np.arange(64)
        views = [rgb[(grid*height+dy)//64][:, (grid*width+dx)//64]
                 for dy, dx in [(0, 0), (height//2, width//2)]]
        rows.append(features(np.stack(views)))
        labels.append(match[1].title())
        groups.append(hashlib.sha256(path.read_bytes()).digest())
    return np.asarray(rows), np.asarray(labels), groups


def linear_model(x, y):
    scaler = StandardScaler().fit(x)
    model = LogisticRegression(alpha=10, max_iter=1000).fit(scaler.transform(x), y)
    weights = model.coef_ / scaler.scale_
    bias = model.intercept_ - weights @ scaler.mean_
    return np.column_stack((weights, bias)).astype('<f4')


def verify_forest(x, y):
    # Independently reproduce the rounded embedded nodes from training rows only.
    clf = ExtraTreesClassifier(n_estimators=72, max_depth=11, min_samples_leaf=3,
                               random_state=26, n_jobs=3).fit(x, y)
    forest = []
    for tree in clf.estimators_:
        t = tree.tree_
        nodes = []
        for i, k in enumerate(t.feature):
            if k < 0:
                scores = t.value[i, 0]
                nodes.append([-1, *np.rint(scores / scores.sum() * 1000).astype(int).tolist()])
            else:
                nodes.append([int(k), round(t.threshold[i], 5), int(t.children_right[i])])
        forest.append(nodes)
    packed = json.dumps(forest, separators=(',', ':')).encode()
    path = Path(__file__).resolve().parents[1] / 'reloop_server/lib/src/forest.dart'
    embedded = re.search(r"const modelData = '([^']+)';", path.read_text())
    if not embedded or gzip.decompress(base64.b64decode(embedded[1])) != packed:
        raise ValueError('Training-only reconstruction does not match embedded forest')
    print('Reconstructed forest SHA256:', hashlib.sha256(packed).hexdigest())


def main(root):
    x, y, groups = training_set(root)
    verify_forest(x[:, 0], y)
    classes, actual = np.unique(y, return_inverse=True)
    votes = np.zeros((*x.shape[:2], len(classes)))
    linear = np.zeros_like(votes[:, 0])
    folds = StratifiedGroupKFold(5, shuffle=True, random_state=26)
    for train, valid in folds.split(x, y, groups):
        assert not set(np.take(groups, train)).intersection(np.take(groups, valid))
        model = ExtraTreesClassifier(n_estimators=72, max_depth=11, min_samples_leaf=3,
                                     random_state=26, n_jobs=3).fit(x[train, 0], y[train])
        for i in range(votes.shape[1]):
            votes[valid, i] = model.predict_proba(x[valid, i])
        w = linear_model(x[train, 0], y[train])
        scores = x[valid, 0] @ w[:, :-1].T + w[:, -1]
        probabilities = np.exp(scores - scores.max(1, keepdims=True))
        linear[valid] = probabilities / probabilities.sum(1, keepdims=True)
    print(f'Training-only grouped validation: {len(actual)} images, {len(set(groups))} unique files')
    for title, scores in [('original', votes[:, 0]), ('two views', votes.mean(1))]:
        guess = scores.argmax(1)
        runner, best = np.sort(scores)[:, -2:].T
        for threshold, gap, trash in [(.50, .15, 1), (.48, .15, 1), (.46, .15, 1),
                                      (.46, .20, .10), (.44, .20, .10), (.44, .22, .10),
                                      (.45, .20, .08), (.46, .18, .08)]:
            keep = ((classes[guess] != 'Trash') & (x[:, 0, 36] >= 4) &
                    (scores[:, -1] <= trash) & (best >= threshold) & (best-runner >= gap))
            print(f'gap={gap} trash<={trash}', end=' ')
            hits = ((guess == actual) & keep).sum()
            print(f'{title} min={threshold}: {hits}/{keep.sum()} correct, '
                  f'accuracy={hits/keep.sum():.2%}, coverage={keep.mean():.2%}, '
                  f'trash accepted={keep[y == "Trash"].sum()}')
    scores = votes[:, 0]
    guess = scores.argmax(1)
    runner, best = np.sort(scores)[:, -2:].T
    for minimum in (.75, .80, .85, .90, .95):
        agree = ((linear.argmax(1) == guess) & (linear.max(1) >= minimum) &
                 (scores[:, -1] <= .08) & (best >= .35))
        keep = ((classes[guess] != 'Trash') & (x[:, 0, 36] >= 4) &
                ((best >= .5) | agree) & (best-runner >= .15))
        hits = ((guess == actual) & keep).sum()
        print(f'Confirmed min={minimum}: {hits}/{keep.sum()} correct, '
              f'accuracy={hits/keep.sum():.2%}, coverage={keep.mean():.2%}, '
              f'trash accepted={keep[y == "Trash"].sum()}')


if __name__ == '__main__':
    main(Path(sys.argv[1]))

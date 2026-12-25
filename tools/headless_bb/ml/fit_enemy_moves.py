"""Fits the tile chooser of `headless_bb_rs/src/policy/enemy/moves.rs` to recorded moves of live enemies.

    cargo run --release --no-default-features --example enemy_moves_dump -- train.bin train_ebc_gen91.jsonl train_new_g92.jsonl
    cargo run --release --no-default-features --example enemy_moves_dump -- hold.bin holdout_ebc_gen91.jsonl holdout_new_slice_g92.jsonl
    python fit_enemy_moves.py train.bin hold.bin ../../headless_bb_rs/src/policy/enemy/moves.bin

One net for each kind of walker (blows to a neighbour, blows over two tiles, shots). It reports on battles it never saw.
"""
import sys

import numpy as np
import torch

TILE, SCENE, HIDDEN, EPOCHS = 44, 16, 32, 28  # the first three as in moves.rs
KINDS = ("melee", "long weapons", "shooters")
DEVICE = "cuda" if torch.cuda.is_available() else "cpu"


def load(path):
    """Moves as (kind, index of the real tile or -1, scene, distance of each tile to the real one, features of each tile)."""
    x, i, moves = np.fromfile(path, dtype=np.float32), 0, []
    while i < len(x):
        kind, _, n, real = (int(v) for v in x[i:i + 4])
        scene = x[i + 4:i + 4 + SCENE]
        i += 4 + SCENE
        tiles = x[i:i + n * (TILE + 1)].reshape(n, TILE + 1)
        i += n * (TILE + 1)
        moves.append((kind, real, scene, tiles[:, 0], tiles[:, 1:]))
    return moves


def pack(moves, kind):
    moves = [m for m in moves if m[0] == kind and m[1] >= 0 and len(m[3]) > 1]
    width = max(len(m[3]) for m in moves)
    feats = np.zeros((len(moves), width, TILE), np.float32)
    apart = np.full((len(moves), width), 99, np.float32)
    known = np.zeros((len(moves), width), bool)
    for i, m in enumerate(moves):
        n = len(m[3])
        feats[i, :n], apart[i, :n], known[i, :n] = m[4], m[3], True
    scene, real = np.stack([m[2] for m in moves]), np.array([m[1] for m in moves], np.int64)
    return [torch.tensor(a).to(DEVICE) for a in (feats, apart, known, scene, real)]


class Net(torch.nn.Module):
    def __init__(self):
        super().__init__()
        self.tile = torch.nn.Linear(TILE, HIDDEN)
        self.scene = torch.nn.Linear(SCENE, HIDDEN, bias=False)
        self.out = torch.nn.Linear(HIDDEN, 1, bias=False)
        self.line = torch.nn.Linear(TILE, 1, bias=False)
        torch.nn.init.zeros_(self.line.weight)

    def forward(self, feats, scene, known):
        hidden = torch.relu(self.tile(feats) + self.scene(scene)[:, None])
        return (self.line(feats) + self.out(hidden)).squeeze(-1).masked_fill(~known, -1e9)

    def floats(self):
        """In the order moves.rs reads them."""
        parts = (self.line.weight[0], self.out.weight[0], self.tile.bias, self.scene.weight.T, self.tile.weight.T)
        return np.concatenate([p.detach().cpu().numpy().astype("<f4").ravel() for p in parts])


def fit(data):
    torch.manual_seed(1)
    feats, _, known, scene, real = data
    net = Net().to(DEVICE)
    opt = torch.optim.AdamW(net.parameters(), lr=3e-3, weight_decay=0.1)
    plan = torch.optim.lr_scheduler.CosineAnnealingLR(opt, EPOCHS)
    for _ in range(EPOCHS):
        for j in torch.randperm(len(real), device=DEVICE).split(128):
            loss = torch.nn.functional.cross_entropy(net(feats[j], scene[j], known[j]), real[j])
            opt.zero_grad()
            loss.backward()
            opt.step()
        plan.step()
    return net


def report(name, net, data):
    feats, apart, known, scene, real = data
    with torch.no_grad():
        logp = torch.log_softmax(net(feats, scene, known), 1)
    best = apart.gather(1, logp.argmax(1)[:, None])[:, 0]
    near = lambda k: f"{100 * (best <= k).float().mean():.0f}%"
    drawn = lambda k: f"{100 * (logp.exp() * (apart <= k)).sum(1).mean():.0f}%"
    print(f"{name}: {len(real)} unseen moves, nll {-logp.gather(1, real[:, None]).mean():.3f}; "
          f"same/<=1/<=2 tiles off: best {near(0)} {near(1)} {near(2)}, drawn {drawn(0)} {drawn(1)} {drawn(2)}")


if __name__ == "__main__":
    train, unseen = load(sys.argv[1]), load(sys.argv[2])
    nets = []
    for kind, name in enumerate(KINDS):
        nets.append(fit(pack(train, kind)))
        report(name, nets[-1], pack(unseen, kind))
    np.concatenate([n.floats() for n in nets]).tofile(sys.argv[3])

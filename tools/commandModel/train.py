#!/usr/bin/env python3
# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""Teaches FunctionGemma 270M to answer a sentence with QUI commands. Runs on a CPU.

    python3 tools/commandModel/train.py <base model folder> <train.jsonl> <out folder> [--epochs 2] [--lr 2e-5] [--batch 16]

The word vectors (two thirds of the weights) stay as they are, and the loss looks at the answer only. Groups of long
sentences are worked off in parts, so 16 GB of memory are enough. The state is written
every 200 steps to <out>/last.pt; the same command goes on from there after an interruption.
"""
import argparse
import json
import math
import random
import resource
import shutil
import time
from pathlib import Path

import torch
from transformers import AutoModelForCausalLM, AutoTokenizer

START, MID, END = "<bos><start_of_turn>user\n", "<end_of_turn>\n<start_of_turn>model\n", "<end_of_turn>"


def part_loss(model, group):
    """The summed loss of the answers."""
    width = max(len(ids) for ids, _ in group)
    ids = torch.zeros(len(group), width, dtype=torch.long)
    mask = torch.zeros_like(ids)
    rows_at, cols_at, want = [], [], []
    for k, (seq, asked) in enumerate(group):
        ids[k, :len(seq)] = torch.tensor(seq)
        mask[k, :len(seq)] = 1
        for c in range(asked - 1, len(seq) - 1):
            rows_at.append(k), cols_at.append(c), want.append(seq[c + 1])
    with torch.autocast("cpu", dtype=torch.bfloat16):
        hidden = model.model(input_ids=ids, attention_mask=mask).last_hidden_state
        logits = model.lm_head(hidden[rows_at, cols_at])
    return torch.nn.functional.cross_entropy(logits.float(), torch.tensor(want), reduction="sum")


def main():
    p = argparse.ArgumentParser()
    p.add_argument("base"), p.add_argument("data"), p.add_argument("out")
    p.add_argument("--epochs", type=float, default=2), p.add_argument("--lr", type=float, default=2e-5)
    p.add_argument("--batch", type=int, default=16), p.add_argument("--steps", type=int, default=0)
    a = p.parse_args()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    tok = AutoTokenizer.from_pretrained(a.base)
    model = AutoModelForCausalLM.from_pretrained(a.base, dtype=torch.float32, attn_implementation="sdpa")
    model.get_input_embeddings().weight.requires_grad_(False)
    model.train()
    model.config.use_cache = False

    rows = []
    for line in open(a.data, encoding="utf-8"):
        e = json.loads(line)
        ask = tok(START + e["prompt"] + MID, add_special_tokens=False)["input_ids"]
        rows.append((ask + tok(e["answer"] + END, add_special_tokens=False)["input_ids"], len(ask)))
    print("%d examples, %.0f tokens on average" % (len(rows), sum(len(r[0]) for r in rows) / len(rows)), flush=True)

    # sentences of the same length go together, the groups in random order
    def batches(epoch):
        r = random.Random(epoch)
        order = list(range(len(rows)))
        r.shuffle(order)
        result = []
        for i in range(0, len(order), a.batch * 50):
            part = sorted(order[i:i + a.batch * 50], key=lambda k: len(rows[k][0]))
            result += [part[k:k + a.batch] for k in range(0, len(part), a.batch)]
        r.shuffle(result)
        return result

    plan = [b for e in range(math.ceil(a.epochs)) for b in batches(e)]
    plan = plan[:a.steps or int(len(rows) / a.batch * a.epochs)]
    params = [q for q in model.parameters() if q.requires_grad]
    opt = torch.optim.AdamW(params, lr=a.lr, weight_decay=0.01)
    warm = min(100, len(plan) // 10 + 1)
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt, lambda s: min((s + 1) / warm, 0.05 + 0.95 * 0.5 * (1 + math.cos(math.pi * min(1, s / len(plan))))))
    begin, last = 0, out / "last.pt"
    if last.exists():
        state = torch.load(last)
        model.load_state_dict(state["model"]), opt.load_state_dict(state["opt"]), sched.load_state_dict(state["sched"])
        begin = state["step"]
        print("goes on from step", begin, flush=True)
    t, total, seen = time.time(), 0.0, 0
    for step in range(begin, len(plan)):
        group = [rows[k] for k in plan[step]]
        size = max(1, 2400 // max(len(ids) for ids, _ in group))
        answers = sum(len(ids) - asked for ids, asked in group)
        for k in range(0, len(group), size):
            loss = part_loss(model, group[k:k + size]) / answers
            loss.backward()
            total += loss.item()
        torch.nn.utils.clip_grad_norm_(params, 1.0)
        opt.step(), sched.step(), opt.zero_grad(set_to_none=True)
        seen += 1
        if (step + 1) % 20 == 0:
            print("step %d/%d  loss %.4f  %.2f s per step  %.1f GB at most" % (
                step + 1, len(plan), total / seen, (time.time() - t) / seen, resource.getrusage(resource.RUSAGE_SELF).ru_maxrss / 2**20), flush=True)
            t, total, seen = time.time(), 0.0, 0
        if (step + 1) % 200 == 0:
            new = out / "new.pt"
            torch.save({"model": model.state_dict(), "opt": opt.state_dict(), "sched": sched.state_dict(), "step": step + 1}, new)
            new.replace(last)
    model.to(torch.bfloat16).save_pretrained(out / "model")
    # the base model's own descriptions: llama.cpp's converter reads the tokenizer that newer transformers write
    # without an error, but then the model answers much worse
    for f in Path(a.base).iterdir():
        if f.suffix in (".json", ".jinja") and "index" not in f.name or f.name == "tokenizer.model":
            shutil.copy(f, out / "model" / f.name)
    print("done", flush=True)


if __name__ == "__main__":
    main()

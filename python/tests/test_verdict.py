"""The judge of a recorded run must see every kind of wrong, so each is planted here once."""

import copy
import random

import pytest
from jwallet_loadgen.verdict import NEVER, NO, UNKNOWN, YES, Commit, History, Op, judge


def transfer(key, start, end, amount, answer=YES, source="a", dest="b"):
    return Op("transfer", key, start, end, answer, ((source, -amount), (dest, amount)), replies=[(answer, key)] * 2)


def read(key, start, end, value, account="a"):
    return Op("read", key, start, end, YES, account=account, value=value)


def commit(op, at):
    return Commit(op.key, at, op.moves, f"j-{op.key}")


def good() -> History:
    """a: 10, 7 after t1, 2 after t2. t3 is refused then, t4 is never answered but goes through, t5 never was."""
    t1, t2 = transfer("t1", 1, 2, 3), transfer("t2", 3, 5, 5)
    t3 = transfer("t3", 6, 7, 4, NO)
    t4, t5 = transfer("t4", 8, NEVER, 2, UNKNOWN), transfer("t5", 8, NEVER, 1, UNKNOWN)
    t4.replies = t5.replies = []
    reads = [read("r0", 0, 0.5, 10), read("r1", 2.5, 2.8, 7), read("r2", 3.5, 4, 2), read("r3", 4.5, 4.8, 2)]
    ops = [t1, t2, t3, t4, t5, *reads, read("r4", 9, 9.5, 2), read("r5", 10, 11, 0), read("r6", 10, 11, 10, "b")]
    commits = [commit(t1, 101), commit(t2, 102), commit(t4, 103)]
    return History(ops, commits, {"a": 10, "b": 0}, {"a": 0, "b": 10}, {"a", "b"})


def test_an_honest_history_passes():
    verdict = judge(good())
    assert verdict.problems == []
    assert verdict.checked["confirmed"] == 2
    assert verdict.checked["never answered, went through"] == 1
    assert verdict.checked["balances read"] == 7


def op(history, key):
    return next(o for o in history.ops if o.key == key)


def lose(h):
    h.commits.pop(0)
    h.last.update(a=3, b=7)


def double(h):
    h.commits.append(Commit("t1", 104, op(h, "t1").moves, "again"))


def refused_but_done(h):
    h.commits.insert(2, commit(op(h, "t3"), 102.5))


def invent(h):
    h.commits.append(Commit("", 104, (("a", -1), ("b", 1)), "stray"))


def wrong_amount(h):
    h.commits[0].moves = (("a", -4), ("b", 4))


def two_answers(h):
    op(h, "t1").replies.append((YES, "another transfer"))


def swap_order(h):
    h.commits[0].at, h.commits[1].at = 102, 101


def stale_read(h):
    op(h, "r1").value = 10


def early_read(h):
    op(h, "r0").value = 7


def backwards_read(h):
    op(h, "r3").value = 7  # r2 already saw what t2 left, and t2 was still under way


def impossible_read(h):
    op(h, "r4").value = 6


def needless_refusal(h):
    op(h, "t3").moves = (("a", -2), ("b", 2))


def below_zero(h):
    t = transfer("t6", 12, 13, 1)
    h.ops.append(t)
    h.commits.append(commit(t, 104))
    h.last.update(a=-1, b=11)


def wrong_balance(h):
    h.last["a"] = 1


@pytest.mark.parametrize(
    ("spoil", "words"),
    [
        (lose, "lost: transfer t1"),
        (double, "doubled: transfer t1"),
        (refused_but_done, "t3 was refused, and went through"),
        (invent, "nobody asked"),
        (wrong_amount, "asked for"),
        (two_answers, "different answers"),
        (swap_order, "out of order on a"),
        (stale_read, "an old balance"),
        (early_read, "from the future"),
        (backwards_read, "an old balance"),
        (impossible_read, "which it never did"),
        (needless_refusal, "at no moment"),
        (below_zero, "fell to -1"),
        (wrong_balance, "holds 1, but"),
    ],
)
def test_every_kind_of_wrong_is_seen(spoil, words):
    history = copy.deepcopy(good())
    spoil(history)
    assert any(words in problem for problem in judge(history).problems)


def test_unrelated_payments_in_reverse_are_counted_and_not_wrong():
    first, second = transfer("t1", 1, 2, 1), transfer("t2", 3, 4, 1, source="c", dest="d")
    history = History(
        [first, second],
        [commit(first, 102), commit(second, 101)],
        dict.fromkeys("abcd", 5),
        {"a": 4, "b": 6, "c": 4, "d": 6},
        set("abcd"),
    )
    verdict = judge(history)
    assert verdict.ok
    assert verdict.checked["unrelated pairs in reverse"] == 1


def test_a_batch_with_one_timestamp_is_judged_as_one_step():
    """Money that comes and goes in one transaction: nobody could see the wallet below zero in between."""
    out, back = transfer("t1", 1, 3, 12), transfer("t2", 1, 3, 4, source="b", dest="a")
    history = History([out, back], [commit(out, 5), commit(back, 5)], {"a": 10, "b": 0}, {"a": 2, "b": 8}, {"a", "b"})
    assert judge(history).ok


def test_a_refusal_in_the_middle_of_a_batch_is_right():
    """a has 10. In one transaction it pays 8, is refused, and is then paid 10: afterwards it holds 12."""
    out, back = transfer("t1", 1, 3, 8), transfer("t3", 1, 3, 10, source="b", dest="a")
    before, after = {"a": 10, "b": 10}, {"a": 12, "b": 8}

    def refused(amount):
        ops = [out, transfer("t2", 1, 3, amount, NO), back]
        return judge(History(ops, [commit(out, 5), commit(back, 5)], before, after, {"a", "b"}))

    assert refused(5).ok
    assert "at no moment was anything short" in refused(2).problems[0]


def random_history(rng: random.Random) -> History:
    """A run on a perfect ledger: each request takes effect at one instant between question and answer."""
    names = "abc"
    held = dict.fromkeys(names, 20)
    moments = []
    for i in range(150):
        start = rng.uniform(0, 60)
        at, end = sorted(rng.uniform(start, start + 3) for _ in range(2))
        moments.append((at, i, start, end))
    ops, commits = [], []
    for at, i, start, end in sorted(moments):
        source, dest = rng.sample(names, 2)
        if rng.random() < 0.4:
            ops.append(read(f"r{i}", start, end, held[source], source))
            continue
        amount = rng.randint(1, 15)
        fits = held[source] >= amount
        t = transfer(f"t{i}", start, end, amount, YES if fits else NO, source, dest)
        if rng.random() < 0.1:
            t.answer, t.end, t.replies = UNKNOWN, NEVER, []
        ops.append(t)
        if fits:
            held[source] -= amount
            held[dest] += amount
            commits.append(commit(t, at))
    return History(ops, commits, dict.fromkeys(names, 20), held, set(names))


@pytest.mark.parametrize("seed", range(20))
def test_no_perfect_run_is_called_wrong(seed):
    assert judge(random_history(random.Random(seed))).problems == []


@pytest.mark.parametrize("seed", range(20))
def test_one_missing_commit_is_noticed_in_a_long_run(seed):
    history, rng = random_history(random.Random(seed)), random.Random(seed)
    history.commits.pop(rng.randrange(len(history.commits)))
    assert not judge(history).ok

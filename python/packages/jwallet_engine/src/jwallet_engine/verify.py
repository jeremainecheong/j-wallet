"""Reads everything a stopped engine has on disk and checks it: every record's hash and place, every rule of the
books, and that the newest snapshot says the same as the whole log."""

from collections import Counter

from . import snapshot
from .books import Books
from .log import Damaged, Position, Reader, Sizes, Storage


def verify(storage: Storage, sizes: Sizes) -> int:
    books = Books()
    reader = Reader(storage, sizes, Position())
    try:
        snapshot.replay(books, iter(reader))
        reader.finish()
    except Damaged as error:
        print(f"DAMAGED: {error}")
        return 1
    problems = []
    totals: Counter = Counter()
    for id, account in books.accounts.items():
        totals[account.currency.decode()] += account.balance
        if account.floor and account.balance < 0:
            problems.append(f"account {id.hex()} holds {account.balance}")
    problems += [f"all accounts in {currency} together hold {total}" for currency, total in totals.items() if total]
    restored, position = snapshot.load(storage)
    snapshot.replay(restored, iter(Reader(storage, sizes, position)))
    if restored.known != books.known or _balances(restored) != _balances(books):
        problems.append("the newest snapshot does not lead to the same books as the whole log")
    for it in problems:
        print(f"WRONG: {it}")
    print(
        f"{reader.position.number - 1:,} records in {reader.position.segment + 1} files, "
        f"{len(books.known):,} journals, {len(books.accounts):,} accounts; {len(problems) or 'no'} problems"
    )
    return 1 if problems else 0


def _balances(books: Books) -> dict[bytes, int]:
    return {id: it.balance for id, it in books.accounts.items()}

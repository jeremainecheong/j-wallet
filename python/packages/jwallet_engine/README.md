# <picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/icons/layers-dark.svg"><img src="../../../docs/images/icons/layers-light.svg" width="26" alt=""></picture> jwallet_engine

A ledger that keeps its balances in memory and writes every change to a log on disk before confirming it, on two machines, and a simulator that tries
to break it. It runs beside the real ledger, and nothing depends on it. Why, how and whose ideas:
[decision 0029](../../../docs/architecture/0029-a-ledger-engine-of-our-own.md).

```sh
make engine-simulate            # thousands of made-up worlds, for a minute (MINUTES=60 for longer)
make engine-mistakes            # put 21 known mistakes in, one at a time, and see whether the simulator notices
make engine-drill               # kill the real program again and again on a real disk
make engine-bench               # how many payments a second
make engine                     # run it beside `make stack` or `make demo`, compared with the ledger every second
```

## Reading the code

Start with `books.py`: 100 lines that hold every rule about money. Then `engine.py` (who waits for what), and `log.py` (what is on disk, and
where the log ends after a crash).

| | |
| --- | --- |
| `wire.py` | Requests and answers as bytes |
| `books.py` | The rules. No disk, clock or network |
| `log.py`, `snapshot.py` | The files, and reading them back |
| `engine.py` | Gathers requests into records, answers when both machines have them on disk. No threads or files |
| `disk.py`, `server.py` | Real files, connections and threads |
| `copy.py` | The copy on the second machine, that everything waits for, and repairs from it |
| `mirror.py` | Follows the real ledger and compares balances |
| `simulator/world.py` | A made-up world: runs all of the above except `disk.py` and `server.py` |
| `simulator/judge.py` | Was anybody told something that is not true? |
| `simulator/mistakes.py` | Mistakes put in on purpose |

## By hand

```sh
jwallet-engine serve FOLDER                    # the engine, on port 7070 of this machine. It waits for its copy
jwallet-engine copy OTHER_FOLDER --host ENGINE # on the second machine: the copy of its log
jwallet-engine verify FOLDER                   # stopped: check every record and every balance
jwallet-engine repair FOLDER OTHER_FOLDER      # stopped: bring damaged records back
jwallet-engine simulate --seed 7 --story       # read one world as a story
```

The first copy that asks becomes the one that counts, for good. When something is wrong:

| | |
| --- | --- |
| The engine refuses to work, a record is damaged or lost | `jwallet-engine repair FOLDER OTHER_FOLDER`, then `serve` again. If it still refuses, go on with the copy: nothing that was confirmed is missing there |
| The copy is damaged | Nothing to do, it asks the engine for what it lost |
| The copy's machine is gone | `jwallet-engine serve FOLDER --new-copy`, once, and a copy in an empty folder |
| The engine's machine is gone | Stop the old engine if it can be reached. `jwallet-engine serve OTHER_FOLDER --new-copy`, once, and a copy in an empty folder |
| Only trying things out | `jwallet-engine serve FOLDER --alone`. It is faster, and the newest payment is on one disk only |

```python
from jwallet_engine import wire
from jwallet_engine.client import Client

client = Client()
client.open([wire.account(ann, b"USD", floor=True), wire.account(funds, b"USD", floor=False)])
client.post([wire.journal(os.urandom(16), b"USD", [(funds, -5000), (ann, 5000)])])  # [0]: applied
client.balances([ann])  # [5000]
```

`post` says for each journal what became of it (`wire.NAMES`). Journals marked `more=True` belong together with the next one: all or
none, and what counts is whether every wallet is at zero or above once all of them have moved.

# <picture><source media="(prefers-color-scheme: dark)" srcset="../../../docs/images/icons/layers-dark.svg"><img src="../../../docs/images/icons/layers-light.svg" width="26" alt=""></picture> jwallet_engine

A ledger that keeps its balances in memory and writes every change to a log on disk, on two machines, before confirming it. A
deterministic simulator tests it. It runs beside the real ledger, and nothing depends on it. Design and credits: [decision
0029](../../../docs/architecture/0029-a-ledger-engine-of-our-own.md).

```sh
make engine-simulate            # thousands of simulated runs, for a minute (MINUTES=60 for longer)
make engine-mistakes            # add 21 known faults, one at a time, and check that the simulator detects them
make engine-drill               # kill the real program repeatedly on a real disk
make engine-bench               # throughput, payments a second
make engine                     # run it beside `make stack` or `make demo`, compared with the ledger every second
```

## Reading the code

Start with `books.py`: 100 lines that contain every rule about money. Then `engine.py` (batching and confirmation), and `log.py`
(the on-disk format and crash recovery).

| | |
| --- | --- |
| `wire.py` | Requests and answers as bytes |
| `books.py` | The rules. No disk, clock or network |
| `log.py`, `snapshot.py` | The files, and reading them back |
| `engine.py` | Batches requests into records and answers when both machines have them on disk. No threads or files |
| `disk.py`, `server.py` | Real files, connections and threads |
| `copy.py` | The synchronous replica on the second machine, and repairs from it |
| `mirror.py` | Follows the real ledger and compares balances |
| `simulator/world.py` | A simulated environment: runs all of the above except `disk.py` and `server.py` |
| `simulator/judge.py` | Checks that every answer a client received is correct |
| `simulator/mistakes.py` | Deliberate faults |

## Commands

```sh
jwallet-engine serve FOLDER                    # the engine, on port 7070 of this machine. It waits for its replica
jwallet-engine copy OTHER_FOLDER --host ENGINE # on the second machine: the replica of its log
jwallet-engine verify FOLDER                   # while stopped: check every record and every balance
jwallet-engine repair FOLDER OTHER_FOLDER      # while stopped: restore damaged records
jwallet-engine simulate --seed 7 --story       # print one simulated run step by step
```

The first replica that connects becomes the permanent one. Recovery:

| | |
| --- | --- |
| The engine refuses to work, a record is damaged or lost | `jwallet-engine repair FOLDER OTHER_FOLDER`, then `serve` again. If it still refuses, switch to the replica, which has every confirmed change |
| The replica is damaged | No action needed: it fetches what it lost from the engine |
| The replica's machine is lost | `jwallet-engine serve FOLDER --new-copy`, once, and a replica in an empty folder |
| The engine's machine is lost | Stop the old engine if it can be reached. `jwallet-engine serve OTHER_FOLDER --new-copy`, once, and a replica in an empty folder |
| For testing only | `jwallet-engine serve FOLDER --alone`. It is faster, but the newest payment is on one disk only |

```python
from jwallet_engine import wire
from jwallet_engine.client import Client

client = Client()
client.open([wire.account(ann, b"USD", floor=True), wire.account(funds, b"USD", floor=False)])
client.post([wire.journal(os.urandom(16), b"USD", [(funds, -5000), (ann, 5000)])])  # [0]: applied
client.balances([ann])  # [5000]
```

`post` returns the result of each journal (`wire.NAMES`). Journals marked `more=True` are linked to the next one: all or none are
applied, and the check that every wallet is at zero or above runs once all of them have been applied.

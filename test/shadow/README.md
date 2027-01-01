# Shadow testing

`deploy/shadow/try.sh` makes two copies of the running database, runs the current core on one and the new one on the other, sends
both the live requests, and compares every answer and then every table. Design and limits: [decision
0031](../../docs/architecture/0031-a-new-version-must-give-the-same-answers.md).

```bash
make stack               # a running jwallet
# ... change something, then
make shadow TRAFFIC=1    # build core and test it. TRAFFIC=1 adds simulated customers; or use the app yourself
```

It ends with `READY` (0), `NOT READY` (1) and the fields that differ, or `NO VERDICT` (3) when there were too few requests or some
were missed. An intended difference goes into [`deploy/shadow/expected.yml`](../../deploy/shadow/expected.yml) with a reason.

- `traffic.rb` simulates customers: 21 actions, in about 90 kinds of call, including refusals, repeated requests and a reused key.
  It needs a core with test money enabled.
- `mistakes.py` tests that shadow testing detects faults. It adds one at a time to the new version, in core's own code or in a
  migration, and counts how many are detected. It needs a recording, which it then uses for all of them:

```bash
SHADOW_KEEP=/tmp/kept make shadow TRAFFIC=1   # keeps the copy and the requests, which contain personal data
make shadow-mistakes KEPT=/tmp/kept           # AT_ONCE=2, about 25 minutes on 4 processors
```

A fault is detected only if the traffic during the run uses the broken function. When you add a way to use jwallet, add it to
`traffic.rb`.

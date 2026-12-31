# Trying a new version on what the running one is asked

`deploy/shadow/try.sh` copies the running database twice, puts the running core on one copy and a new one on the other, asks both what
customers are asking the running one at that moment, and compares every answer and then every table. Why it works that way, and what it
cannot see: [decision 0031](../../docs/architecture/0031-a-new-version-must-give-the-same-answers.md).

```bash
make stack               # a running jwallet
# ... change something, then
make shadow TRAFFIC=1    # build core and try it. TRAFFIC=1 adds made-up customers, or click around yourself
```

It ends with `READY` (0), `NOT READY` (1) and the fields that differ, or `NO VERDICT` (3) when too little was asked or something was
missed. A difference that is meant goes into [`deploy/shadow/expected.yml`](../../deploy/shadow/expected.yml) with a reason.

- `traffic.rb` is the made-up customers: 21 things people do, in about 90 kinds of call, among them refusals, repeated requests and a key
  that is used twice. It needs a core that hands out test money.
- `mistakes.py` shows that a trial notices mistakes. It puts one at a time into the new version, in core's own code or in a migration, and
  counts. It needs a recording, which it then uses for all of them:

```bash
SHADOW_KEEP=/tmp/kept make shadow TRAFFIC=1   # keeps the copy and the requests. They hold personal data
make shadow-mistakes KEPT=/tmp/kept           # AT_ONCE=2, about 25 minutes on 4 processors
```

A mistake is only noticed when somebody does during the trial what it breaks. When you add a way to use jwallet, add it to `traffic.rb`.

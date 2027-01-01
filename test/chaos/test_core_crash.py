"""Kill core hard in the middle of load, start it again, and prove that every
request ends with one definite outcome and the ledger still counts.

Needs CHAOS_CORE_KILL_CMD and CHAOS_CORE_START_CMD (for example
"docker kill core" and "docker start core", or on Kubernetes
"kubectl -n jwallet delete pod -l app.kubernetes.io/name=core --grace-period=0 --force"
with a no-op start, since the Deployment brings a new pod up by itself).
"""

import os
import subprocess
import threading
import time

import pytest
from conftest import DB_URL, TARGET, reachable, wait_for
from jwallet_loadgen import runner

KILL = os.environ.get("CHAOS_CORE_KILL_CMD")
START = os.environ.get("CHAOS_CORE_START_CMD")


@pytest.mark.skipif(not (KILL and START), reason="set CHAOS_CORE_KILL_CMD and CHAOS_CORE_START_CMD")
def test_core_killed_mid_load_loses_and_doubles_nothing(core, db):
    result: dict[str, runner.RunResult] = {}
    loading = threading.Event()
    load = threading.Thread(
        target=lambda: result.update(
            run=runner.run_scenario(core, "spread", DB_URL, threads=8, duration_s=8, wallets=40, loading=loading)
        )
    )
    load.start()
    # Opening the wallets takes longer on a busy machine. Killed during that, core is back before the load begins.
    assert loading.wait(timeout=120), "the load never began"
    time.sleep(1)
    subprocess.run(KILL, shell=True, check=True)
    time.sleep(1)
    subprocess.run(START, shell=True, check=True)
    assert wait_for(lambda: reachable(TARGET), timeout=120), "core did not come back"
    load.join(timeout=300)

    run = result["run"]
    assert run.problems == [], run.problems
    assert run.resolved_after_run["still_unknown"] == 0
    # The fault really happened: some attempts hit a dead core.
    assert run.metrics["error_codes"].get("UNAVAILABLE", 0) + run.metrics["error_codes"].get("DEADLINE_EXCEEDED", 0) > 0

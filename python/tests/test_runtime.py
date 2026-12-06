from jwallet_common import runtime


def test_report_has_gil_facts():
    facts = runtime.report("test")
    assert set(facts) >= {"python", "free_threaded_build", "gil_enabled"}


def test_free_threaded_build_runs_without_gil():
    # On 3.14t, importing everything this service needs must leave the GIL off.
    import jwallet_recon.worker  # noqa: F401

    if runtime.free_threaded_build():
        assert runtime.gil_enabled() is False

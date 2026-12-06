"""Runtime facts every service reports at startup.

A C extension that does not declare free-threading support turns the GIL back
on when it is imported, with only a warning. Reporting the real state makes a
silently re-enabled GIL visible instead of quietly skewing benchmarks.
"""

import logging
import sys
import sysconfig

log = logging.getLogger(__name__)


def free_threaded_build() -> bool:
    """True when this interpreter was built without the GIL (3.14t)."""
    return bool(sysconfig.get_config_var("Py_GIL_DISABLED"))


def gil_enabled() -> bool:
    """True when the GIL is active right now."""
    check = getattr(sys, "_is_gil_enabled", None)
    return True if check is None else check()


def report(service: str) -> dict[str, object]:
    facts = {
        "service": service,
        "python": sys.version.split()[0],
        "free_threaded_build": free_threaded_build(),
        "gil_enabled": gil_enabled(),
    }
    if facts["free_threaded_build"] and facts["gil_enabled"]:
        log.warning("%s: free-threaded build but the GIL is ON; an extension re-enabled it", service)
    log.info("runtime %s", facts)
    return facts

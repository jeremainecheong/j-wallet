"""Turns run results into JSON (for comparing builds) and Markdown (for people)."""

import json
from pathlib import Path


def to_json(env: dict, probe: dict | None, runs: list, gil_after: bool) -> dict:
    return {
        "environment": {**env, "gil_enabled_after_run": gil_after},
        "probe": probe,
        "runs": [
            {
                "scenario": r.scenario,
                "status": "SKIPPED" if r.skipped else ("VALID" if r.valid else "VOID"),
                "skipped": r.skipped,
                "description": r.description,
                "metrics": r.metrics,
                "resolved_after_run": r.resolved_after_run,
                "problems": r.problems[:50],
                "problem_count": len(r.problems),
            }
            for r in runs
        ],
    }


def _gil_line(env: dict) -> str:
    build = "free-threaded (3.14t)" if env["free_threaded_build"] else "default (with GIL)"
    before, after = env["gil_enabled"], env["gil_enabled_after_run"]
    state = "OFF for the whole run" if not before and not after else ("ON" if before else "turned ON during the run")
    return f"Python {env['python']}, {build} build. GIL: **{state}**."


def to_markdown(doc: dict) -> str:
    env = doc["environment"]
    lines = [f"### Load run: Python {env['python']}", "", _gil_line(env), ""]
    if probe := doc.get("probe"):
        lines += [
            f"CPU probe: the same pure-Python work on 1 thread took {probe['one_thread_s']} s; "
            f"{probe['threads']} copies on {probe['threads']} threads took {probe['n_threads_s']} s, "
            f"a speedup of **{probe['speedup']}x** (ideal {probe['threads']}x, about 1x with a GIL).",
            "",
        ]
    lines += [
        "| scenario | status | committed/s | p50 ms | p99 ms | committed | declined | tech errors | retries "
        "| client cores busy |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for run in doc["runs"]:
        m = run["metrics"]
        if run["status"] == "SKIPPED":
            lines.append(f"| {run['scenario']} | SKIPPED | | | | | | | | |")
            continue
        lat = m["latency_ms"]
        lines.append(
            f"| {run['scenario']} | **{run['status']}** | {m['committed_per_s']} | {lat['p50']} | {lat['p99']} "
            f"| {m['committed']} | {m['declined']} | {m['technical_errors']} | {m['retries']} "
            f"| {m['client_parallelism']} |"
        )
    lines.append("")
    for run in doc["runs"]:
        if run["skipped"]:
            lines.append(f"- {run['scenario']} skipped: {run['skipped']}")
        if run["status"] == "VOID":
            lines.append(f"- **{run['scenario']} is VOID** ({run['problem_count']} problems), first ones:")
            lines += [f"  - {p}" for p in run["problems"][:10]]
        if run["metrics"].get("error_codes"):
            lines.append(f"- {run['scenario']} attempts by status: {run['metrics']['error_codes']}")
    return "\n".join(lines) + "\n"


def compare(paths: list[Path]) -> str:
    """Side-by-side table of several report JSONs, e.g. one per Python build."""
    docs = [json.loads(p.read_text()) for p in paths]
    lines = [
        "### 3.14 vs 3.14t",
        "",
        "| build | GIL | probe speedup | scenario | status | committed/s | p99 ms | client cores busy |",
        "|---|---|---:|---|---|---:|---:|---:|",
    ]
    for doc in docs:
        env = doc["environment"]
        build = f"{env['python']}{'t' if env['free_threaded_build'] else ''}"
        gil = "on" if env["gil_enabled"] or env["gil_enabled_after_run"] else "off"
        speedup = (doc.get("probe") or {}).get("speedup", "")
        for run in doc["runs"]:
            m = run["metrics"] or {}
            lines.append(
                f"| {build} | {gil} | {speedup} | {run['scenario']} | {run['status']} "
                f"| {m.get('committed_per_s', '')} | {(m.get('latency_ms') or {}).get('p99', '')} "
                f"| {m.get('client_parallelism', '')} |"
            )
    return "\n".join(lines) + "\n"


def journeys_markdown(rows: list[dict], threads: int) -> str:
    lines = [
        f"### Through edge_api, {threads} threads",
        "",
        "| journey | status | per s | p50 ms | p95 ms | p99 ms | requests | failed |",
        "|---|---|---:|---:|---:|---:|---:|---:|",
    ]
    for r in rows:
        lat = r["latency_ms"]
        lines.append(
            f"| {r['journey']} | **{r['status']}** | {r['per_s']} | {lat['p50']} | {lat['p95']} | {lat['p99']} "
            f"| {r['requests']} | {r['failed']} |"
        )
    lines += [f"- **{r['journey']} is VOID**: {p}" for r in rows for p in r["problems"]]
    return "\n".join(lines) + "\n"


def fuzz_markdown(row: dict) -> str:
    counts = ", ".join(f"{n:,} {what}" for what, n in sorted(row["counts"].items(), key=lambda c: -c[1]))
    verdict = "books agree to the cent" if not row["problems"] else f"WRONG in {len(row['problems'])} ways"
    return "\n".join([f"seed {row['seed']}: **{verdict}**. {counts}", *(f"  - {p}" for p in row["problems"][:20])])


def steady_markdown(row: dict) -> str:
    lat, told = row["latency_ms"], row["with_retries_ms"]
    lines = [
        f"{row['requests']:,} requests, {row['success_rate']:.4%} worked first time "
        f"({row['failed_first_try']} did not: {row['first_try_statuses'] or 'none'}), "
        f"{row['never_answered']} never did.",
        f"From due to answered: p50 {lat['p50']} ms, p95 {lat['p95']}, p99 {lat['p99']}, p99.9 {lat['p99.9']}, "
        f"slowest {lat['p100']}. With retries: p99 {told['p99']} ms, slowest {told['p100']}.",
        f"{row['confirmed_money_moves']:,} payments and transfers were confirmed, "
        f"{row['lost_money_moves']} are missing.",
        "",
        "| from | requests | failed | p50 ms | p99 ms |",
        "|---:|---:|---:|---:|---:|",
        *(f"| {w['from_s']} s | {w['requests']} | {w['failed']} | {w['p50']} | {w['p99']} |" for w in row["windows"]),
        "",
        "| request | p50 ms | p99 ms |",
        "|---|---:|---:|",
        *(f"| {kind} | {k['p50']} | {k['p99']} |" for kind, k in row["by_kind"].items()),
    ]
    if row["sent_late"] > row["requests"] / 100:
        lines += [
            "",
            f"The load generator sent {row['sent_late']} requests late: raise --threads before trusting the times.",
        ]
    lines += [f"- event {e}" for e in row["events"]]
    if row["sizes"]:
        lines += [
            "",
            "| service | MB early | MB late | MB per hour | files | threads |",
            "|---|---:|---:|---:|---|---|",
        ]
        lines += [
            f"| {n} | {s['mb_early']} | {s['mb_late']} | {s['mb_per_hour']} | {s['files_early']} to {s['files_late']} "
            f"| {s['threads_early']} to {s['threads_late']} |"
            for n, s in row["sizes"].items()
        ]
    lines += [f"- **WRONG**: {p}" for p in row["problems"]]
    return "\n".join(lines) + "\n"

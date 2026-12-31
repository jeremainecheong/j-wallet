#!/usr/bin/env python3
"""The drill of run.sh, which starts the servers and sets the variables that this reads."""

import json
import os
import shlex
import signal
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

LASTS = int(os.environ["VAULT_LOGIN_SECONDS"])
WORK = Path(os.environ["WORK"])
VAULT = "http://127.0.0.1:8290"
URL = "postgresql://nobody@127.0.0.1:26457/jwallet?sslmode=disable"
problems: list[str] = []


def sh(command: str) -> str:
    done = subprocess.run(command, shell=True, capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(f"{command}: {done.stderr}")
    return done.stdout


def sql(statement: str) -> list[str]:
    out = sh(f"{os.environ['COCKROACH_EXEC']} ./cockroach sql --format=tsv -e {shlex.quote(statement)}")
    return out.splitlines()[1:]


def token(*args: str) -> str:
    return sh(f"python3 test/vault/kubernetes.py token {' '.join(args)}").strip()


def vault(path: str, body: dict | None = None, key: str = "") -> tuple[int, dict]:
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(f"{VAULT}/v1/{path}", data, {"X-Vault-Token": key})
    try:
        with urllib.request.urlopen(request, timeout=10) as answer:
            return answer.status, json.loads(answer.read() or b"{}")
    except urllib.error.HTTPError as error:
        return error.code, {}


def check(what: str, good: bool, more: str = "") -> None:
    print(f"  {'ok     ' if good else 'PROBLEM'} {what}{': ' if more else ''}{more}", flush=True)
    if not good:
        problems.append(what)


class Worker:
    def __init__(self, name: str, command: list[str], service: str) -> None:
        self.name, self.log = name, WORK / f"{name}.log"
        jwt = WORK / f"{service}.jwt"
        jwt.write_text(token(service))
        env = {**os.environ, "VAULT_ADDR": VAULT, "VAULT_TOKEN_FILE": str(jwt)}
        env |= {"DATABASE_URL": URL, "RECON_DATABASE_URL": URL, "BUNDLE_GEMFILE": f"{os.getcwd()}/ruby/core/Gemfile"}
        self.process = subprocess.Popen(command, env=env, stdout=self.log.open("w"), stderr=subprocess.STDOUT)

    def lines(self, since: float, until: float = 1e12) -> list[tuple[float, str, float, str]]:
        found = []
        for line in self.log.read_text().splitlines():
            at, what, took, detail = [*line.split(" ", 3), "", "", ""][:4]
            if at.replace(".", "", 1).isdigit() and since <= float(at) < until:
                found.append((float(at), what, float(took), detail))
        return found

    def report(self, since: float, until: float = 1e12) -> tuple[int, list[str], set[str], str]:
        lines = self.lines(since, until)
        done = sorted(took for _, what, took, _ in lines if what == "ok")
        errors = [f"{at - since:.1f} s {detail}" for at, what, _, detail in lines if "error" in what]
        users = {detail for _, what, _, detail in lines if what == "ok"}
        slowest = f"half within {done[len(done) // 2]:.0f} ms, slowest {done[-1]:.0f} ms" if done else "nothing worked"
        return len(done), errors, users, slowest


def quiet(workers: list[Worker], since: float, what: str, at_least_users: int = 1) -> None:
    for worker in workers:
        done, errors, users, slowest = worker.report(since)
        check(
            f"{what}, {worker.name}",
            done > 50 and not errors and len(users) >= at_least_users,
            f"{done} transactions as {len(users)} users, {len(errors)} failed, {slowest} {errors[:2] or ''}",
        )


def recovers(workers: list[Worker], since: float, what: str, within: float) -> None:
    """Failures are allowed, but only for so long, and work goes on after them."""
    for worker in workers:
        lines = worker.lines(since)
        failed = [at for at, kind, _, _ in lines if "error" in kind]
        last = max(failed, default=since) - since
        after = sum(kind == "ok" for at, kind, _, _ in lines if at > since + last)
        kinds = sorted({detail for _, kind, _, detail in lines if "error" in kind})[:3]
        check(
            f"{what}, {worker.name}",
            last < within and after > 50,
            f"{len(failed)} of {len(lines)} failed, the last after {last:.1f} s {kinds or ''}",
        )


def main() -> int:
    ruby = shlex.split(os.environ.get("RUBY", "ruby"))
    sh("uv sync --quiet --project python")  # and then without uv, which would not pass on a signal
    began = time.time()
    core = Worker("ruby", [*ruby, "test/vault/worker.rb"], "core")
    recon = Worker("python", ["python/.venv/bin/python", "test/vault/worker.py"], "recon")
    workers = [core, recon]
    try:
        while not all(w.lines(0) for w in workers):
            if time.time() - began > 40 or any(w.process.poll() is not None for w in workers):
                sys.exit("\n".join(w.log.read_text()[-2000:] for w in workers))
            time.sleep(0.2)

        print(f"1. Logins last {LASTS} seconds; the services work for {2 * LASTS + 4}")
        start = time.time()
        time.sleep(2 * LASTS + 4)
        quiet(workers, start, "nobody notices a new login", 3)
        times = [at for at, what, _, _ in core.lines(start) if what == "stream"]
        gaps = [b - a for a, b in zip(times[:-1], times[1:], strict=True)]
        check("the stream goes on", bool(gaps) and max(gaps) < 4, f"longest silence {max(gaps, default=0):.1f} s")
        old = sorted(core.report(start)[2])[0]
        check("the first user is gone", old not in "\n".join(sql("SELECT username FROM [SHOW USERS]")), old)

        print("2. Who gets a login")
        code, _ = vault("auth/kubernetes/login", {"role": "core", "jwt": token("core", "another-key")})
        check("a forged token is refused", code in (400, 403), str(code))
        code, _ = vault("auth/kubernetes/login", {"role": "core", "jwt": token("recon")})
        check("recon cannot say it is core", code in (400, 403), str(code))
        _, logged_in = vault("auth/kubernetes/login", {"role": "recon", "jwt": token("recon")})
        key = logged_in["auth"]["client_token"]
        check("recon gets its own", vault("database/creds/recon", key=key)[0] == 200)
        check("but not that of core", vault("database/creds/core", key=key)[0] == 403)
        check("nor may it change Vault", vault("database/roles/recon", {"db_name": "jwallet"}, key)[0] == 403)
        for role in ("ruby_core", "vault_admin", "root"):
            try:
                url = f"postgresql://{role}:guess@localhost:26257/jwallet?sslmode=disable"
                sh(f"{os.environ['COCKROACH_EXEC']} ./cockroach sql --url '{url}' -e 'SELECT 1'")
                check(f"{role} cannot log in with a guess", False)
            except RuntimeError:
                check(f"{role} cannot log in with a guess", True)

        print("3. Vault restarts, and is away for 2 seconds")
        start = time.time()
        sh("docker stop -t 1 jwallet-login-vault")
        time.sleep(2)
        sh("docker start jwallet-login-vault")
        time.sleep(LASTS)
        quiet(workers, start, "nobody notices", 2)

        print(f"4. Vault is away for {2 * LASTS} seconds, longer than a login lasts")
        start = time.time()
        sh("docker stop -t 1 jwallet-login-vault")
        time.sleep(2 * LASTS)
        quiet(workers, start, "the connections there are go on")
        sh("docker start jwallet-login-vault")
        back = time.time()
        time.sleep(LASTS * 1.5)
        recovers(workers, back, "well again soon after Vault is back", 20)

        print("5. Somebody ends every login of both")
        for service in ("core", "recon"):
            sh(f"deploy/k8s/scripts/vault.sh cut {service}")
        cut = time.time() - 2
        time.sleep(LASTS * 0.8)
        recovers(workers, cut, "new ones by themselves", 6)

        alive = sql("SELECT DISTINCT user_name FROM [SHOW CLUSTER SESSIONS] WHERE user_name LIKE 'core-%'")
        check(
            "no connection outlives its user", set(alive) <= set(sql("SELECT username FROM [SHOW USERS]")), str(alive)
        )

        print("6. The services stop")
        for worker in workers:
            worker.process.send_signal(signal.SIGTERM)
        for worker in workers:
            worker.process.wait(20)
        time.sleep(1)
        left = [u for u in sql("SELECT username FROM [SHOW USERS]") if u.startswith(("core-", "recon-"))]
        check("their users are gone at once", not left, " ".join(left))
        total = sql("SELECT sum(amount) FROM jwallet.public.drill")
        check("no money appeared or went missing", total == ["20000"], total[0])

        print("7. Vault loses everything it had")
        forgotten = "core-1600000000-abc123"
        sql(f'CREATE USER "{forgotten}"')
        sh(f"docker rm -f jwallet-login-vault; rm -rf {WORK}/vault/data {WORK}/vault/unseal/*; test/vault/run.sh vault")
        check(
            "users it can no longer take away are gone",
            forgotten not in "\n".join(sql("SELECT username FROM [SHOW USERS]")),
        )
        code, logged_in = vault("auth/kubernetes/login", {"role": "core", "jwt": token("core")})
        check(
            "set up anew, it gives out logins",
            code == 200 and vault("database/creds/core", key=logged_in["auth"]["client_token"])[0] == 200,
        )
    finally:
        for worker in workers:
            worker.process.kill()
    print("no problems" if not problems else f"{len(problems)} problems")
    return bool(problems)


if __name__ == "__main__":
    sys.exit(main())

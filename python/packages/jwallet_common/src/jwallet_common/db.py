"""Connection pool for the python_recon role.

That role can read the ledger and write only the recon and reporting schemas,
so Python cannot issue a financial command even by mistake.
"""

import os

from psycopg_pool import ConnectionPool

from . import db_login


def pool(url: str | None = None, max_size: int = 16) -> ConnectionPool:
    url = url or os.environ["RECON_DATABASE_URL"]
    login = db_login.of_process()
    if login is None:
        return ConnectionPool(url, min_size=1, max_size=max_size, open=True)
    return login.watch(
        ConnectionPool(
            url, connection_class=db_login.Connection, check=db_login.check, min_size=1, max_size=max_size, open=True
        )
    )

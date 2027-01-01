"""Where everything is. The defaults are those of the local stack."""

import os
from dataclasses import dataclass, field


def _env(name: str, default: str) -> str:
    return os.environ.get(name) or default


@dataclass(frozen=True)
class Settings:
    database: str = field(
        default_factory=lambda: _env("LAKE_DATABASE_URL", "postgresql://python_lake@localhost:26257/jwallet?sslmode=disable")
    )
    # The storage as we see it, and as the database does.
    storage: str = field(default_factory=lambda: _env("LAKE_STORAGE_URL", "http://localhost:8333"))
    storage_for_database: str = field(default_factory=lambda: _env("LAKE_STORAGE_URL_FOR_DATABASE", "http://lake-storage:8333"))
    bucket: str = field(default_factory=lambda: _env("LAKE_BUCKET", "lake"))
    region: str = field(default_factory=lambda: _env("LAKE_REGION", "us-east-1"))
    access_key: str = field(default_factory=lambda: _env("LAKE_ACCESS_KEY", "lake"))
    secret_key: str = field(default_factory=lambda: _env("LAKE_SECRET_KEY", "local-only-lake-key"))
    # Four tasks at once, however many processors there are: that is what the memory below is for. Or a Spark cluster's address.
    master: str = field(default_factory=lambda: _env("LAKE_SPARK_MASTER", "local[4]"))
    memory: str = field(default_factory=lambda: _env("LAKE_MEMORY", "1g"))
    jars: str = field(default_factory=lambda: _env("LAKE_JARS", ""))
    # How often the database hands over what is new, in seconds.
    send_every: int = field(default_factory=lambda: int(_env("LAKE_SEND_EVERY", "30")))
    # Files that no longer belong to the lake are deleted after this many days, and with them what they said of people who left.
    keep_old_files_days: float = field(default_factory=lambda: float(_env("LAKE_KEEP_OLD_FILES_DAYS", "3")))

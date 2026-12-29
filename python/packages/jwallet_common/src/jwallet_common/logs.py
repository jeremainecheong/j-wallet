"""JSON logs for the Python services: one object per line, the same field names
as the Ruby services, with personal data and secrets masked."""

import json
import logging
import os
import re
from datetime import UTC, datetime

MASK = "[redacted]"
_SECRETS = re.compile(
    r"\b(?:sk|rk|pk|jw)_(?:test|live)_\w+"
    r"|\bwhsec_[\w+/=]+"
    r"|\b(?:pi|seti|vs|cs)_[A-Za-z0-9]+_secret_[A-Za-z0-9]+"
    r"|\bBearer\s+[\w.~+/=-]+"
    r"|(?<=://)[^/\s:@]+:[^/\s@]+(?=@)"
    r"|[\w.%+-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}",
    re.IGNORECASE,
)


def redact(text: str) -> str:
    return _SECRETS.sub(MASK, text)


class JsonFormatter(logging.Formatter):
    def __init__(self, service: str) -> None:
        super().__init__()
        self._service = service

    def format(self, record: logging.LogRecord) -> str:
        level = "warn" if record.levelname == "WARNING" else record.levelname.lower()
        line = {
            "time": datetime.fromtimestamp(record.created, UTC)
            .isoformat(timespec="milliseconds")
            .replace("+00:00", "Z"),
            "level": level,
            "service": self._service,
            "logger": record.name,
            "message": redact(record.getMessage()),
        }
        if record.exc_info:
            line["backtrace"] = redact(self.formatException(record.exc_info)).splitlines()[-12:]
        return json.dumps(line)


def setup(service: str) -> None:
    handler = logging.StreamHandler()
    handler.setFormatter(JsonFormatter(service))
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"), handlers=[handler], force=True)

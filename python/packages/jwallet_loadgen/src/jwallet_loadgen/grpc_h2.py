"""A unary gRPC client over cleartext HTTP/2, in pure Python.

grpcio has no free-threaded build, so importing it would switch the GIL back
on and make every thread in loadgen take turns. gRPC on the wire is simple
enough to speak directly: HTTP/2 POST to /package.Service/Method, a 5-byte
length prefix before each protobuf message, and the status in trailers.
h2 (pure Python) handles the framing, so nothing here needs the GIL.

One Channel is one TCP connection carrying one call at a time. Give each
thread its own Channel: no locks, no shared state, so threads really run in
parallel on 3.14t.
"""

import os
import socket
import time
from dataclasses import dataclass
from urllib.parse import unquote

import h2.config
import h2.connection
import h2.events

# Status codes from grpc/status.h, the ones loadgen cares about by name.
OK = 0
CANCELLED = 1
UNKNOWN = 2
INVALID_ARGUMENT = 3
DEADLINE_EXCEEDED = 4
NOT_FOUND = 5
PERMISSION_DENIED = 7
RESOURCE_EXHAUSTED = 8
FAILED_PRECONDITION = 9
ABORTED = 10
UNIMPLEMENTED = 12
INTERNAL = 13
UNAVAILABLE = 14

# Core closes a connection after a minute, so that clients spread over its copies. h2 cannot finish a call on a
# connection that is being closed, so ours are replaced well before, between two calls.
MAX_AGE = 25.0

CODE_NAMES = {v: k for k, v in dict(globals()).items() if k.isupper() and isinstance(v, int)}


@dataclass(frozen=True, slots=True)
class Reply:
    code: int
    message: str = ""
    body: bytes = b""

    @property
    def ok(self) -> bool:
        return self.code == OK

    @property
    def code_name(self) -> str:
        return CODE_NAMES.get(self.code, str(self.code))


def caller_token() -> str:
    """The token core knows loadgen by; the first one while it is being replaced ("new,old")."""
    return os.environ.get("CORE_TOKEN_LOADGEN", "").split(",")[0].strip()


class Channel:
    def __init__(self, target: str, connect_timeout: float = 5.0, token: str | None = None):
        host, _, port = target.rpartition(":")
        self.host, self.port = host or "localhost", int(port)
        self.authority = f"{self.host}:{self.port}"
        self.connect_timeout = connect_timeout
        token = caller_token() if token is None else token
        self._auth = [("authorization", f"Bearer {token}")] if token else []
        self._sock: socket.socket | None = None
        self._conn: h2.connection.H2Connection | None = None
        self._opened = 0.0

    # -- connection ---------------------------------------------------------

    def _connect(self) -> None:
        sock = socket.create_connection((self.host, self.port), timeout=self.connect_timeout)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        conn = h2.connection.H2Connection(h2.config.H2Configuration(client_side=True, header_encoding="utf-8"))
        conn.initiate_connection()
        sock.sendall(conn.data_to_send())
        self._sock, self._conn = sock, conn
        self._opened = time.monotonic()

    def close(self) -> None:
        if self._sock is not None:
            try:
                self._sock.close()
            finally:
                self._sock = self._conn = None

    def __enter__(self) -> Channel:
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    # -- calls --------------------------------------------------------------

    def _start(self, method: str, payload: bytes, timeout: float) -> int:
        if time.monotonic() - self._opened > MAX_AGE:
            self.close()
        if self._conn is None:
            self._connect()
        assert self._conn is not None and self._sock is not None
        stream_id = self._conn.get_next_available_stream_id()
        self._conn.send_headers(
            stream_id,
            [
                (":method", "POST"),
                (":scheme", "http"),
                (":path", method),
                (":authority", self.authority),
                ("content-type", "application/grpc"),
                ("te", "trailers"),
                *self._auth,
                ("grpc-timeout", f"{max(1, int(timeout * 1000))}m"),
            ],
        )
        self._conn.send_data(stream_id, b"\x00" + len(payload).to_bytes(4, "big") + payload, end_stream=True)
        self._sock.sendall(self._conn.data_to_send())
        return stream_id

    def unary(self, method: str, payload: bytes, timeout: float = 5.0) -> Reply:
        """Calls method ("/jwallet.core.v1.WalletService/Transfer"). Never raises for transport
        failures: they come back as UNAVAILABLE or DEADLINE_EXCEEDED, whose outcome is unknown."""
        deadline = time.monotonic() + timeout
        try:
            stream_id = self._start(method, payload, timeout)
            return self._read(stream_id, deadline)
        except TimeoutError:
            self.close()
            return Reply(DEADLINE_EXCEEDED, "client deadline exceeded; outcome unknown")
        except (OSError, h2.exceptions.ProtocolError) as e:
            self.close()
            return Reply(UNAVAILABLE, f"transport: {type(e).__name__}: {e}; outcome unknown")

    def send_and_drop(self, method: str, payload: bytes, until=None, timeout: float = 10.0) -> bool:
        """Sends a call, then closes the connection without reading the reply.

        This is the "lost response" fault: the server may well have committed,
        but the client never learns the outcome and has to retry with the same
        idempotency key. With `until` (a no-argument callable), the drop waits
        until it returns true, for example until the commit is visible, so the
        test knows the response was lost after the commit and not before it.
        Returns whether `until` became true (True when not given).
        """
        self._start(method, payload, timeout=30.0)
        reached = True
        if until is not None:
            deadline = time.monotonic() + timeout
            while not (reached := until()) and time.monotonic() < deadline:
                time.sleep(0.01)
        self.close()
        return bool(reached)

    def _read(self, stream_id: int, deadline: float) -> Reply:
        assert self._conn is not None and self._sock is not None
        headers: dict[str, str] = {}
        body = bytearray()
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError
            self._sock.settimeout(remaining)
            data = self._sock.recv(65536)
            if not data:
                raise ConnectionResetError("server closed the connection")
            ended = False
            for event in self._conn.receive_data(data):
                if getattr(event, "stream_id", stream_id) != stream_id:
                    continue
                match event:
                    case h2.events.ResponseReceived() | h2.events.TrailersReceived():
                        headers.update(event.headers)
                    case h2.events.DataReceived():
                        body += event.data
                        self._conn.acknowledge_received_data(event.flow_controlled_length, stream_id)
                    case h2.events.StreamEnded():
                        ended = True
                    case h2.events.StreamReset():
                        raise ConnectionResetError(f"stream reset, error code {event.error_code}")
                    case h2.events.ConnectionTerminated():
                        if not ended:
                            raise ConnectionResetError(f"connection terminated, error code {event.error_code}")
            if pending := self._conn.data_to_send():
                self._sock.sendall(pending)
            if ended:
                return _reply(headers, bytes(body))


def _reply(headers: dict[str, str], body: bytes) -> Reply:
    if headers.get(":status") != "200":
        return Reply(UNAVAILABLE, f"http status {headers.get(':status')}")
    code = int(headers.get("grpc-status", UNKNOWN))
    message = unquote(headers.get("grpc-message", ""))
    if code != OK:
        return Reply(code, message)
    if len(body) < 5 or body[0] != 0:
        return Reply(INTERNAL, "malformed or compressed response frame")
    size = int.from_bytes(body[1:5], "big")
    return Reply(OK, message, body[5 : 5 + size])

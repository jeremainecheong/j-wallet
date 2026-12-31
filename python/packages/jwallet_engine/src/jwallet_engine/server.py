"""Connections and threads around the engine.

    network threads  read requests, take them apart, send answers. As many as you like
    log              asks the engine for the next record and puts it on disk
    books            the only thread that touches a balance: applies records, answers reads
    files            makes the log's next file ahead of time, and starts a process that saves a snapshot

Every thread but `books` works on bytes or waits for a disk, and that is what free-threaded Python can do at the same
time.
"""

import gc
import logging
import os
import selectors
import socket
import subprocess
import sys
import threading
import time
from collections import deque
from queue import SimpleQueue

from . import copy, log, snapshot, wire
from .disk import Folder, buffer
from .engine import IDLE, Engine, Waiting, Write
from .log import Sizes

logger = logging.getLogger("jwallet_engine")
MOST_UNSENT = 64 << 20


class Connection:
    __slots__ = ("closed", "frames", "network", "socket", "unsent")

    def __init__(self, sock: socket.socket, network: Network, longest: int):
        self.socket = sock
        self.network = network
        self.frames = wire.Frames(longest)
        self.unsent = bytearray()
        self.closed = False


class Network(threading.Thread):
    """Looks after some of the connections."""

    def __init__(self, server: Server, number: int):
        super().__init__(name=f"network-{number}", daemon=True)
        self.server = server
        self.selector = selectors.DefaultSelector()
        self.inbox: deque = deque()  # sockets to look after, and (connection, answer) to send
        self.bell, self.ringer = socket.socketpair()
        self.bell.setblocking(False)
        self.ringer.setblocking(False)
        self.selector.register(self.bell, selectors.EVENT_READ)

    def give(self, items: list) -> None:
        self.inbox.extend(items)
        try:
            self.ringer.send(b"!")
        except BlockingIOError:
            pass  # it has rung often enough

    def run(self) -> None:
        with self.server.stop_on_failure():
            while True:
                for key, events in self.selector.select():
                    if key.fileobj is self.bell:
                        self.bell.recv(4096)
                        self._empty_inbox()
                    elif events & selectors.EVENT_READ:
                        self._read(key.data)
                    if key.data and events & selectors.EVENT_WRITE:
                        self._send(key.data)

    def _empty_inbox(self) -> None:
        touched = {}
        while self.inbox:
            item = self.inbox.popleft()
            if isinstance(item, socket.socket):
                connection = Connection(item, self, self.server.sizes.body)
                self.selector.register(item, selectors.EVENT_READ, connection)
            elif not item[0].closed:
                item[0].unsent += item[1]
                touched[item[0]] = True
        for connection in touched:
            self._send(connection)

    def _read(self, connection: Connection) -> None:
        if connection.closed:
            return
        try:
            data = connection.socket.recv(1 << 18)
            if not data:
                return self._close(connection)
            requests = []
            for kind, number, body in connection.frames.feed(data):
                if kind == wire.COPY:
                    found = copy.answer(self.server.engine, self.server.folder, body)
                    connection.unsent += wire.frame(kind | wire.ANSWERED, number, found)
                    self._send(connection)
                    continue
                requests.append(Waiting(connection, kind, number, body, wire.decode(kind, body)))
            self.server.take(requests)
        except wire.Malformed as error:
            connection.unsent += wire.frame(wire.REJECTED, 0, str(error).encode())
            self._send(connection)
            self._close(connection)
        except OSError:
            self._close(connection)

    def _send(self, connection: Connection) -> None:
        if connection.closed:
            return
        try:
            while connection.unsent:
                sent = connection.socket.send(connection.unsent)
                del connection.unsent[:sent]
        except BlockingIOError:
            pass
        except OSError:
            return self._close(connection)
        if len(connection.unsent) > MOST_UNSENT:
            return self._close(connection)  # asks and never listens
        wanted = selectors.EVENT_READ | (selectors.EVENT_WRITE if connection.unsent else 0)
        self.selector.modify(connection.socket, wanted, connection)

    def _close(self, connection: Connection) -> None:
        if not connection.closed:
            connection.closed = True
            self.selector.unregister(connection.socket)
            connection.socket.close()


class Server:
    def __init__(self, folder: Folder, sizes: Sizes, host: str, port: int, networks: int, snapshot_every: int):
        self.folder = folder
        self.sizes = sizes
        self.snapshot_every = snapshot_every
        folder.lock()
        if not folder.direct:
            logger.warning("this file system has no O_DIRECT: fine for trying things out, not for keeping money")
        began = time.monotonic()
        self.engine = Engine.start(folder, sizes, buffer(sizes.record))
        self.started_in = time.monotonic() - began
        self.lock = threading.Lock()  # around submit, next_write and written
        self.work = threading.Condition(self.lock)  # for the log thread
        self.room = threading.Condition(self.lock)  # for network threads that have to wait
        self.files = threading.Condition(self.lock)  # for the files thread
        self.to_books: SimpleQueue[Write | list[Waiting]] = SimpleQueue()
        self.listener = socket.create_server((host, port), backlog=1024)
        self.port = self.listener.getsockname()[1]
        self.networks = [Network(self, number) for number in range(networks)]
        self.synced_seconds = 0.0

    def run(self) -> None:
        # Nothing here makes cycles, and with a million journals in memory looking for them takes long.
        gc.freeze()
        gc.disable()
        for network in self.networks:
            network.start()
        for name in ("log", "books", "files"):
            threading.Thread(target=self._guarded, args=(getattr(self, f"_{name}"),), name=name, daemon=True).start()
        logger.info(
            "ready on port %d with %d records, read in %.2f s", self.port, self.engine.safe.number - 1, self.started_in
        )
        turn = 0
        while True:
            sock, _ = self.listener.accept()
            sock.setblocking(False)
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self.networks[turn % len(self.networks)].give([sock])
            turn += 1

    def stop_on_failure(self) -> _StopOnFailure:
        return _StopOnFailure()

    def _guarded(self, loop) -> None:
        with self.stop_on_failure():
            loop()

    def take(self, requests: list[Waiting]) -> None:
        reads = [it for it in requests if it.kind == wire.READ]
        if reads:
            self.to_books.put(reads)
        if len(reads) == len(requests):
            return
        with self.lock:
            while not self.engine.has_room():
                self.room.wait()
            for request in requests:
                if request.kind != wire.READ:
                    self.engine.submit(request)
            self.work.notify()

    def _log(self) -> None:
        engine = self.engine
        while True:
            with self.lock:
                while not (write := engine.next_write(time.monotonic(), time.time_ns() // 1000)):
                    self.work.wait(IDLE if engine.unproven else None)
                self.room.notify_all()
            began = time.monotonic()
            self.folder.append(write)
            now = time.monotonic()
            self.synced_seconds += now - began
            with self.lock:
                engine.written(now)
                self.files.notify()
            if write.requests:
                self.to_books.put(write)

    def _books(self) -> None:
        engine = self.engine
        while True:
            work = self.to_books.get()
            if isinstance(work, Write):
                replies = engine.apply(work)
            else:
                replies = [
                    (it.who, wire.frame(wire.READ | wire.ANSWERED, it.number, engine.read(it.rows))) for it in work
                ]
            for network in self.networks:
                if mine := [it for it in replies if it[0].network is network]:
                    network.give(mine)

    def _files(self) -> None:
        saved = snapshot.newest(self.folder)
        snapshots: subprocess.Popen | None = None
        while True:
            with self.lock:
                while (segment := self.engine.needs_segment()) is None and (
                    self.engine.reached - saved < self.snapshot_every or (snapshots and snapshots.poll() is None)
                ):
                    self.files.wait()
                reached = self.engine.reached
            if segment is None:
                # A process of its own, that nobody waits for. When it was a thread here, a long one kept the log
                # without a next file, and everybody waited 20 seconds.
                command = "snapshot", str(self.folder.path), "--before", str(reached)
                sizes = "--segment", str(self.sizes.segment >> 20)
                snapshots = subprocess.Popen([sys.executable, "-m", "jwallet_engine", *command, *sizes])
                saved = reached
                continue
            try:
                log.make_segment(self.folder, segment, self.sizes)
            except OSError as error:  # a full disk, most likely. Nothing is lost: requests wait
                logger.error("cannot make the log's next file: %s", error)
                time.sleep(1)
                continue
            with self.lock:
                self.engine.segment_ready()
                self.work.notify()


class _StopOnFailure:
    """A thread that fails takes the process with it. Above all the log's: after a failed write or sync nobody knows
    what is on the disk, so nothing more may be confirmed. The next start reads what is there."""

    def __enter__(self) -> None: ...

    def __exit__(self, kind, error, trace) -> None:
        if error:
            logger.critical("stopping: %s", error, exc_info=error)
            logging.shutdown()
            os._exit(1)

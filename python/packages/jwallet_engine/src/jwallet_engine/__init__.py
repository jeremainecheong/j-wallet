"""A ledger that keeps its balances in memory and writes every change to a log on disk before confirming it.

The parts, from the inside out:

    wire      how requests and answers look as bytes
    books     the rules of the money: accounts, journals, balances. No disk, no clock, no network
    log       the file format, and finding out after a crash where the log ends
    snapshot  the books at one moment, so that a start need not read the whole log
    engine    who waits for what: gathers requests, says what to write next, answers once it is on disk
    disk      real files
    server    real connections and threads

The simulator replaces the last two and runs everything else as it is.
"""

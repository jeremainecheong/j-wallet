"""Exports the state of J-Wallet's money as Prometheus metrics.

Service metrics say whether requests succeed. This says whether the money is
right, read from the database itself, so it still tells the truth when a
service is down, has a bug, or never noticed that something got stuck.
"""

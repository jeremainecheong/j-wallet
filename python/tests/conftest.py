import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(__file__))

from stripe_stub import StripeStub  # noqa: E402


@pytest.fixture
def stripe_stub():
    stub = StripeStub()
    yield stub
    stub.close()

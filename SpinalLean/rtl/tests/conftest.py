import sys
from pathlib import Path

import pytest

sys.path[:0] = [str(Path(__file__).resolve().parents[1]), str(Path(__file__).parent)]

from spinallean_rtl.lean import Lean


@pytest.fixture(scope="session")
def lean() -> Lean:
    """A missing tool is an error, not a skip."""
    return Lean(timeout=900)

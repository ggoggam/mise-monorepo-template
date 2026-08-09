import pytest

from hello_py import greet


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("", "hello, world"),
        ("monorepo", "hello, monorepo"),
    ],
)
def test_greet(name: str, expected: str) -> None:
    assert greet(name) == expected

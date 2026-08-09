"""Example project demonstrating the per-project layout.

Its own mise.toml and pre-commit config, its own catalog entry — but its
dependencies are locked in the workspace root's uv.lock.
"""


def greet(name: str) -> str:
    """Return a greeting, defaulting to "world" for an empty name."""
    return f"hello, {name or 'world'}"

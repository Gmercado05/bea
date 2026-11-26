"""Data layer for Bea's offline campus demo."""

from .campus import (
    CATEGORIES,
    CONTACTS,
    DEFAULT_DESTINATION,
    DEFAULT_ORIGIN,
    EDGES,
    NODES,
    PLACES,
    REPORTERS,
)
from .repository import Repository

__all__ = [
    "CATEGORIES",
    "CONTACTS",
    "DEFAULT_DESTINATION",
    "DEFAULT_ORIGIN",
    "EDGES",
    "NODES",
    "PLACES",
    "REPORTERS",
    "Repository",
]

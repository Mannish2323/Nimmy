"""
Nimmy Core Module Proxy
Re-exports NimmyCore and helpers from the root core.py module for consistent package imports.
"""

from core import (
    BASE_DIR,
    DATA_DIR,
    DB_PATH,
    EXPORT_DIR,
    RULES_FILE,
    NimmyCore,
    get_nimmy_core,
)

__all__ = [
    "BASE_DIR",
    "DATA_DIR",
    "DB_PATH",
    "EXPORT_DIR",
    "RULES_FILE",
    "NimmyCore",
    "get_nimmy_core",
]

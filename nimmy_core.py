"""
nimmy_core.py
Re-exports NimmyCore and core system paths/utilities from core.py.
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

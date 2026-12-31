# UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
"""His languages, in priority order, selectable (stated by Masih, 2026-12-19).

Only the languages he knows are extracted. The list is a setting he edits:
Q/settings/speechLanguages.json, e.g. ["pes", "eng", "ita", "arb", "tur"].
Codes are ISO 639-3 (the codes phone recognizers such as Allosaurus use).
"""
import json
import os
from pathlib import Path

KNOWN = {          # code: (name, in his own words where given)
    "pes": "Persian (Farsi, Iranian)",
    "eng": "English",
    "ita": "Italian",
    "arb": "Arabic (some)",
    "tur": "Turkish (some)",
}
DEFAULT_ORDER = ["pes", "eng", "ita", "arb", "tur"]


def settingsPath(q_root=None) -> Path:
    root = Path(q_root or os.environ.get("UNIOS_Q", Path.home() / "storage" / "shared" / "Q"))
    return root / "settings" / "speechLanguages.json"


def selected(q_root=None) -> list[str]:
    """The selected languages, highest priority first. Unknown codes are dropped:
    only languages he knows are extracted."""
    path = settingsPath(q_root)
    order = DEFAULT_ORDER
    if path.exists():
        try:
            order = json.loads(path.read_text())
        except (OSError, json.JSONDecodeError):
            pass
    chosen = [code for code in order if code in KNOWN]
    return chosen or DEFAULT_ORDER[:1]


def select(codes: list[str], q_root=None) -> list[str]:
    """Save a new selection (order = priority)."""
    chosen = [code for code in codes if code in KNOWN]
    path = settingsPath(q_root)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(chosen))
    return chosen

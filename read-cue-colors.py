import json
import sys
from pathlib import Path
from xml.etree import ElementTree

from pyrekordbox import MasterDatabase


# Desktop RGB swatches measured in rekordbox:
# https://github.com/fantuz/recordbox/blob/main/app/src/model.rs
PALETTE = (
    0x305AFF, 0x5073FF, 0x508CFF, 0x50A0FF, 0x50B4FF, 0x50B0F2, 0x50AEE8, 0x45ACDB,
    0x00E0FF, 0x19DAF0, 0x32D2E6, 0x21B4B9, 0x20AAA0, 0x1FA392, 0x19A08C, 0x14A584,
    0x14AA7D, 0x10B176, 0x30D26E, 0x37DE5A, 0x3CEB50, 0x28E214, 0x7DC13D, 0x8CC832,
    0x9BD723, 0xA5E116, 0xA5DC0A, 0xAAD208, 0xB4C805, 0xB4BE04, 0xBAB404, 0xC3AF04,
    0xE1AA00, 0xFFA000, 0xFF9600, 0xFF8C00, 0xFF7500, 0xE0641B, 0xE0461E, 0xE0301E,
    0xE02823, 0xE62828, 0xFF376F, 0xFF2D6F, 0xFF127B, 0xF51E8C, 0xEB2DA0, 0xE637B4,
    0xDE44CF, 0xDE448D, 0xE630B4, 0xE619DC, 0xE600FF, 0xDC00FF, 0xCC00FF, 0xB432FF,
    0xB93CFF, 0xC542FF, 0xAA5AFF, 0xAA72FF, 0x8272FF, 0x6473FF, 0x000000, 0xFFFFFF,
)
COLORFUL = (43, 8, 23, 60, 19, 38, 1, 32)
SETTINGS = (
    Path.home() / "Library/Application Support/Pioneer/rekordbox6/rekordbox3.settings"
)


def colorful_mode():
    try:
        root = ElementTree.parse(SETTINGS)
        setting = root.find(".//*[@name='HotCueColorType']")
        return setting is not None and setting.get("val") == "4"
    except (OSError, ElementTree.ParseError):
        return False


def slot_for_kind(kind):
    if 1 <= kind <= 3:
        return kind - 1
    if 5 <= kind <= 17:
        return kind - 2
    return None


def colors_for_deck(connection, deck, colorful):
    if not deck:
        return None
    rows = connection.exec_driver_sql(
        """
        SELECT content.ID, cue.Kind, cue.InMsec, cue.OutMsec, cue.ColorTableIndex
        FROM djmdContent AS content
        LEFT JOIN djmdArtist AS artist ON artist.ID = content.ArtistID
        LEFT JOIN djmdCue AS cue ON cue.ContentID = content.ID
        WHERE content.Title = ? AND COALESCE(artist.Name, '') = ?
        """,
        (deck["title"], deck["artist"]),
    )
    candidates = {}
    for content_id, kind, start, end, color in rows:
        cues = candidates.setdefault(content_id, {})
        slot = slot_for_kind(kind) if kind is not None else None
        if slot is not None:
            cues[slot] = (start, end, color)

    times = deck.get("times")
    if times is not None:
        candidates = {
            key: cues for key, cues in candidates.items() if all(
                shown is None
                or (shown == -1 and slot not in cues)
                or (slot in cues and cues[slot][0] // 1000 == shown)
                for slot, shown in enumerate(times)
            )
        }
    if len(candidates) != 1:
        return None

    colors = {}
    for slot, (_, end, index) in next(iter(candidates.values())).items():
        if not index or not 1 <= index <= len(PALETTE):
            is_loop = end is not None and end >= 0
            index = 36 if is_loop else COLORFUL[slot % 8] if colorful else 22
        colors[slot] = PALETTE[index - 1]
    return colors


def main():
    database = MasterDatabase()
    for line in sys.stdin:
        try:
            decks = json.loads(line)
            with database.engine.connect() as connection:
                # This helper exclusively queries the live library, including the WAL.
                connection.exec_driver_sql("PRAGMA query_only = ON")
                colorful = colorful_mode()
                colors = [colors_for_deck(connection, deck, colorful) for deck in decks]
            print(json.dumps(colors), flush=True)
        except Exception as error:
            print(type(error).__name__, file=sys.stderr, flush=True)
            print("null", flush=True)


if __name__ == "__main__":
    main()

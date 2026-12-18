# Launchpad Cue Bridge

Shows and triggers rekordbox Hot Cue slots on a Launchpad Mini MK3. Each
deck gets a 4×4 block at the top of the grid.

```text
Deck 1    Deck 2
A B C D   A B C D
E F G H   E F G H
I J K L   I J K L
M N O P   M N O P
V I D +   V I D +   Stems / semitone up
V I D −   V I D −   Stem FX / semitone down
```

Press a bright pad to trigger its cue or a dim pad to set a cue at the
current playhead position. To delete a cue, hold the red round button at
the bottom of the right-hand column, then press the cue pad.

The fifth row toggles Vocal (green), Inst (red) and Drums (blue) on each
deck. The sixth row selects which stems receive effects. rekordbox applies
that selection globally, so the two FX groups mirror one another. Enabled
controls are solid, disabled controls blink, and controls awaiting their
first MIDI status stay dim.

The rightmost cells of each block in rows five and six shift the deck's key
up (+, amber) or down (−, purple) by one semitone per press.

Open **CUE → Настроить раскладку…** to edit the 8×8 grid. Click a labeled
pad, then an empty cell to move it or another labeled pad to swap them.
**Применить** updates the Launchpad immediately and saves the layout for the
next launch. On upgrade, new controls are added in free cells without
moving existing assignments.

**CUE → Насыщенные цвета** boosts occupied pads by default while retaining
the cue's hue. Turn it off to send the original rekordbox RGB values.

1. Build with `zsh build.sh` and open `build/Launchpad Cue Bridge.app`.
2. With the DDJ-FLX4 connected, open rekordbox in Performance mode. Open
   **MIDI**, select **Launchpad Cue Bridge**, and import the included
   `Launchpad Cue Bridge.midi.csv` into that virtual device.
3. Load a track in each deck. If a track was already loaded when the bridge
   started, reload it to refresh the cue state. The **CUE** menu shows the
   connection and the number of active slots.

For RGB colors, set up the read-only library helper and give **Launchpad Cue
Bridge** macOS Accessibility access from the **CUE** menu. The helper uses
the track and cue times shown in Performance mode to find the corresponding
entries in the local rekordbox library. An active cue is shown in white
while its color is unavailable.

```sh
support="$HOME/Library/Application Support/Launchpad Cue Bridge"
uv venv --python 3.13 --allow-existing "$support/venv"
uv pip install --python "$support/venv/bin/python" pyrekordbox==0.5.0
```

The bridge sets the Launchpad to Programmer Mode. Quit from the CUE menu to
clear the assigned pads. To return to the Launchpad's normal mode, reconnect it.

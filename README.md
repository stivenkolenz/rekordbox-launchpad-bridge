# Launchpad Cue Bridge

Shows filled Hot Cue slots from rekordbox on a Launchpad Mini MK3. The first
row shows deck 1, the second shows deck 2, and each row is ordered A–H.
The eight slot colors are fixed. The Launchpad is used as a display.

1. Build with `zsh build.sh` and open `build/Launchpad Cue Bridge.app`.
2. With the DDJ-FLX4 connected, open rekordbox in Performance mode. Open
   **MIDI**, select **Launchpad Cue Bridge**, and import the included
   `Launchpad Cue Bridge.midi.csv` into that virtual device.
3. Load a track in each deck. If a track was already loaded when the bridge
   started, reload it to refresh the cue state. The **CUE** menu shows the
   connection and the number of active slots.

The bridge sets the Launchpad to Programmer Mode. Quit from the CUE menu to
clear the two rows. To return to the Launchpad's normal mode, reconnect it.

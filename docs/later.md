# Later: things deliberately left for after the current milestone

Each entry says what is missing, why it waited, and where it belongs.

## Networking

- **Reconnecting** (GDD "Disconnecting": a player may rejoin within 5
  minutes). Needs a full state snapshot for a peer that joins mid-match: the
  ship assignment, every door, crate, station and pickup, the aliens, the
  clock and the player's own private state. M3.5 only keeps the character
  standing for `disconnect_grace_seconds` and then kills it. Build it after
  Gate 3, once the rest of Phase 3 is solid.
- **Hold times are trusted.** Clients run the hold timers (search, weld,
  surgery...) and the host accepts the finished request without timing it.
  Good enough for friends; harden it if strangers ever play together.
- **Shot directions are trusted.** The host checks the fire rate, the origin
  and the pellet count, but not that the directions match where the player
  looks.

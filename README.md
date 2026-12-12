# Replay Atlas

A local companion for live spectating and replay review in Age of Empires II Definitive Edition on Apple silicon. The app reads modern `.aoe2record` files. Live spectating was tested with the native Feral build 188329. Saved recordings were tested from builds 179158, 180059, 185872 and 188329. Other recording formats, including CaptureAge `.caderec`, are unsupported. This is an independent app.

## Review a match

1. Open Replay Atlas. It reads the recording headers in the Feral Steam profiles on this Mac. Press ⌘R to refresh or ⌘O to choose another recording. Search by map, player, civilization, matchup or filename date such as `2026.12.12`.
2. Select a match and drag the timeline to scrub. Play at 1× through 16×, or step by ten seconds. All times are in game time. The bars count issued commands in each interval. They include the game’s initial settings and commands that were later canceled.
3. Click a player to filter the log and map. Search for an order such as “Barracks” or choose a category such as Research. Click a command to jump to it. **Reset** clears all command filters.
4. The order map shows targets from the preceding minute. A ring marks the selected target. Commands without coordinates have no marker. Dots show where orders were issued, so they cannot establish a unit’s position or the outcome of an order.
5. In **Age times**, click a time to jump to a recorded age completion. Gold diamonds mark these notifications. The research order in the log usually occurs earlier. A dash means the replay lacks a recognized notification for that age.
6. **Stockpile** estimates the sum of food, wood, gold and stone from recorded synchronization samples. Press ⌘E to save the currently filtered commands for the entire match as CSV. The file includes player names.

## Follow AoE2

Click **Follow AoE2** in Replay Atlas before or during a session. The companion waits for the native game to open a recording.

- **Live spectator** — In AoE2, go to Multiplayer → Find Custom Game → Spectate Games. Select a match and click Spectate Game. When AoE2 writes the first commands, Replay Atlas opens that match. It follows the newest recorded time and keeps your command filters across updates. The game’s spectator delay applies. Orders arrive in batches, which can add several seconds of lag. The clock tracks the file even if you pause or rewind the in-game view.
- **Following replay** — Play a saved recording in AoE2. The timeline estimates the current position from the file offset. Buffering can shift it by several seconds.
- **Waiting for game** — No supported session is active yet. A recording needs to be available on disk. When the game closes the recording, the last timeline stays visible and the companion waits for the next match.

Choose a different recording, seek manually or click the toolbar button again to disconnect. A warning triangle means a recording has no end-of-game record.

Replay Atlas checks the Feral process’s recording descriptors with macOS `lsof` every 1.5 seconds. The tested version opens saved replays read-only and writes multiplayer recordings in 4 KiB batches. Spectator detection uses the recorded viewpoint, opening synchronization events and absence of player camera events. This pattern is specific to the observed format and may change with updates. The app reads local files without modifying them, reading process memory, controlling AoE2 or connecting to game servers.

## Build and test

The target is arm64 macOS 14 or later. The build uses the Swift compiler, Apple frameworks and standard macOS tools. Development used Apple Swift 6.4.2. No package download or account is required.

```sh
./build.sh
./test.sh
```

The first command creates a locally signed app and writes `build/Replay Atlas.zip`. The signature is ad hoc. There is no Apple notarization. The second command tests descriptor parsing, spectator detection and incomplete orders, then checks the local library for ordered timestamps, player assignments, histogram totals, map sizes and age notifications. Use `./test.sh --self-test` to run the synthetic tests without a local library. Pass recording paths to `./test.sh` to restrict the check to specific files. No recordings are included here.

## Format and data credits

The Swift decoder uses the [aoc-mgz](https://github.com/happyleavesaoc/aoc-mgz) operation layout and timing conventions. Its MIT notice is included in `MGZ-LICENSE.txt`. [aoe2-record-viewer](https://github.com/ozansahal/aoe2-record-viewer) was a reference for current Definitive Edition headers. The lookup tables in `Names.json` use [aoc-reference-data](https://github.com/SiegeEngineers/aoc-reference-data) 2.0.42 and names and age notification templates from the installed game. Future updates may change the format or identifiers.

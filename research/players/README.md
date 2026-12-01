# Third-party players (study only)

Clones of other music players, kept so we can read their code while planning
Spotilark features. Nothing here is shipped, imported into the app, or linked
against. Licences stay with each project; borrowed code needs its notice kept.

## Layout

```
research/players/
  <name>/
    repo/        shallow clone of the player, pinned to a tag or commit
    ANALYSIS.md  what it is, how it works, what is worth borrowing
```

The clones are git-ignored (`research/players/*/repo/`). The notes are tracked.

## Players studied

| Player | Version | Licence | Notes |
| --- | --- | --- | --- |
| ZYX | v1.2.0 (`8e09cbf`) | MIT | [`zyx/ANALYSIS.md`](zyx/ANALYSIS.md) |

Feature gaps and borrowable ideas for Spotilark: `docs/`.

## Adding a player

1. Shallow-clone the smallest useful ref:
   `git clone --depth 1 --branch <tag> <url> research/players/<name>/repo`
2. Never download, unpack or run an APK/IPA. Source only.
3. Write `ANALYSIS.md` next to the clone: stack, feature map with file paths,
   data that leaves the device, licence, and a ranked borrow list.
4. If it belongs in a comparison, add a row above and a note in `docs/`.
5. Do not copy code into `lib/` without keeping the upstream copyright notice
   and confirming the licence is GPLv3-compatible (MIT, Apache-2.0, BSD are;
   check per project).

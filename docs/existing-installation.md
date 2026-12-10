# Using an existing installation

*For:* Maintainers, and the engine side for the game-folder contract. *Covers:* how the setup takes the game files from a Battlefield 2 1.50 installation which is on the computer already (Steam, a retail disc, Wine or Proton), which of its files are copied and checked, and what the generation looks like.

## What the user does

The welcome page offers "Use an Existing Installation…" beside the disc. The
user chooses the game's folder (on Steam: right-click the game, Manage, Browse
local files) and enters its CD key (Steam shows it with the game). The setup
copies and checks the game files, publishes a generation and continues with the voice setup and
the launcher as after an installation from disc. A Deluxe or Complete
installation asks for the Special Forces key unless "Install Special Forces"
is unchecked.

## Copies of the game files, links to the other mods

[CHOSEN, not recovered] Owner decision (2026-12-04): the game's own files are copied, the folder's other mods are linked.
The generation `GameData/1.50-<id>` holds:

| In the generation | What it is | Why |
| --- | --- | --- |
| `mods/bf2/...`, `mods/xpack/...` (as far as the manifest lists them), `python/`, `admin/`, `pylib-2.3.4.zip` | copies of the files OpenBF2 needs (the asset, localization, settings and script roles below), at their manifest paths (lower case) | OpenBF2 never depends on the folder staying as it is: a later BF2Hub update, a repair or an uninstall of the original game does not touch it |
| `mods/<name>`, one per other directory of the folder's `mods/` | a link to `<folder>/mods/<name>` | third-party mods (often several GB) are used in place and follow the folder as they come and go |

Each file is checked while it is copied, from the very bytes that are written, so the copy needs one read of
about 3.3 GB and no second pass. Too little free space for the copy is refused before anything is written.
Links are symbolic links, on Windows directory junctions, which need neither administrator rights nor developer
mode (`src/links.h`). No executable, DLL or PunkBuster file of the folder is copied or linked, so a
BF2Hub-patched `BF2.exe` (it imports `bf2hbc.dll` instead of `WS2_32.dll`) never matters.

The client still runs in the generation, as for a disc installation ([client-artifact.md](client-artifact.md)).
Settings the game saves below `mods/bf2/settings/` stay in OpenBF2's copy; the folder's game keeps its own.
A mod linked from the folder saves into the folder, as there. The setup writes nothing into the folder and
only reads it, so a folder on a read-only drive (such as an NTFS volume mounted by macOS) works.

Mods of the setup's own library (`CustomMods/`) are linked as for a disc installation; a mod of the folder with
the same name comes first. Generations made before this change (links for `mods/bf2`, `python`, `Admin`) keep
working: the verification and the stamps follow links either way.

## What is checked

[CHOSEN, not recovered] OpenBF2 depends only on the game's assets and scripts,
never on a retail binary. Every path of the edition's content manifest
(`core/content-*.tsv`) has one of these roles (`linkedRole` in `src/existing.cpp`):

| Role | Paths | Rule |
| --- | --- | --- |
| asset | everything else below `mods/<mod>/` | must exist and match the manifest |
| localization | `mods/<mod>/localization/`, `mods/bf2/locale` | may be missing (another language); a file which is there must match |
| settings | `mods/<mod>/settings/` | must exist; the game saves over these |
| script | `python/`, `admin/`, `pylib-2.3.4.zip`, `mods/<mod>/python/` | a changed or missing script is reported, never refused |
| unused | executables, DLLs, `pb/`, `AdminUtils/`, `Support/`, `Redist/`, … | neither linked nor checked |

Scripts only run when the player hosts a game (single player, co-op, a local
server): the engine starts Python only in `GameServer::startServer`. A changed
script therefore only changes games the player hosts, and the setup reports the
scripts once, after linking. File names are compared in any case: a Windows
installation spells `mods/bf2/Levels/Dalian_plant/...`, the manifests are lower
case. Like the Linux client, a name which exists as written is taken as it is,
any other is looked up in any case, and two names which differ only in case are
refused.

Special Forces: an installation with `mods/xpack/levels/` is offered as
Complete and checked against `content-complete-150.tsv`, otherwise as BF2
against `content-150.tsv`. The assets of Deluxe and Complete are the same;
only the Complete installer's `mods/bf2/locale` differs, which is optional.

The start-up quick check works as for a disc installation:
`Setup/Verified-<generation>.tsv` records size and modification time of every
file the full verification checked. A changed asset or script, or a language or
script which appeared since, opens the launcher with the note that the data has
not been verified. "Verify Game Data…" updates the mod links and checks the copies again; on failure
it asks to choose the folder again with "Use an Existing Installation…", which copies its files anew (repair the
folder first if needed; on Steam: Verify integrity of game files).

## Receipt

`Setup/Receipt-<id>.txt` of a generation from an existing installation (the format name stays `linked-v1`):

```
openbf2-setup-linked-v1
source=<the folder, absolute, UTF-8>
<SHA-256 of the manifest>
edition=complete            (Complete; complete-base without Special Forces; nothing for BF2)
generation=GameData/1.50-<id>
```

`Setup/Current.txt` names generation and receipt as for a disc installation;
replacing it is the commit point. A copy or check which fails before that
removes the new generation again, never following a link.

## Removing

Removing a generation removes its links, never their targets
(`removeGeneration`). The Windows uninstaller removes every junction and
symbolic link in `%LOCALAPPDATA%\OpenBF2` before it deletes that folder, so the
deletion cannot reach into the folder of the installation. On macOS and Linux,
deleting the data folder removes symbolic links, not their targets.

## Evidence

- Boot Camp's read-only Deluxe 1.50 installation, verified with the linked version of this code through
  scratch links against `content-complete-150.tsv`: the assets pass, the two
  scripts it changed (`python/bf2/__init__.py`, `python/bf2/stats/rank.py`) are
  reported, 23 localization files of other languages are missing, and its own mod
  `bf2all64` is linked. (That version refused the read-only folder; copying accepts it.)
- A 1.50 installation from disc (macOS), copied with `bf2_setup existing FOLDER SUPPORT_ROOT MANIFEST`
  against `content-150.tsv`: 542 files, 3.3 GB, in 14 seconds; one optional localization file missing.
- A BF2 1.50 installation with BF2Hub, compared by its hash list with the same
  rule: every asset and script matches; BF2Hub changes only `BF2.exe` and
  `bf2_w32ded.exe`, which are not used.
- `tests/existing_install.cpp` checks the copies, the mod links, roles, stamps, the refusals and a read-only
  folder on a small tree spelled as Windows spells it; `tests/setup_test.cpp` the pages.

## Limits


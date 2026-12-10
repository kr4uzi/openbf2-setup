# Native client artifact contract

This page describes the unchanged macOS bundle contract. The explicit shared
`ClientLayout` also supports the [Linux artifact contract](linux-distribution.md),
whose libraries live in `lib/` instead of `Contents/MacOS`.

*For:* Maintainers and the OpenBF2 engine side. *Covers:* the contract for the embedded native client: the files, the CI entry point, and everything the launcher does with the client at run time (arguments, environment, files, locks).

The setup app (`OpenBF2.app`, which is also the launcher) embeds the OpenBF2 macOS client at build
time and starts it from the Play page. The engine build supplies the client as
a directory; the setup build copies exactly four native files and the OpenAL
Soft licence material out of it and never modifies, re-links or re-signs the
source. This page is the contract between
the two build systems.

## Directory layout

```text
<client-dir>/
  bf2_client          Mach-O executable, universal (arm64 + x86_64)
  libdice_py.dylib    Mach-O dynamic library, universal
  libaidll.dylib      Mach-O dynamic library, universal
  libopenal.1.dylib   OpenAL Soft (with EAX), Mach-O dynamic library, universal
  OpenAL-Soft-NOTICE.txt
  licenses/OpenAL-Soft-COPYING.txt
  licenses/OpenAL-Soft-patches/*.patch
  openal-soft-<version>.tar.bz2       the exact source; exactly one
```

`bf2_client` loads `libopenal.1.dylib` from its own folder at run time (it is not
a link-time dependency, so `otool -L bf2_client` does not list it); without it
the game has no sound. OpenAL Soft is LGPL, so its notice, licence, the patches
applied and the exact source go into the bundle with it, at
`Contents/Resources/OpenAL-Soft/` with the relative paths above. Other files in
the directory (maps, other licences, README, the dedicated-server `bf2`) are
ignored. Symlinks are rejected. Nothing else is read.

## Requirements checked by `macos/embed-client.sh`

For each of the four native files, for **both** architectures:

| Check | Rule |
| --- | --- |
| Architectures | `lipo -verify_arch arm64 x86_64` succeeds (a thin file is rejected) |
| File type | `bf2_client` is an executable Mach-O with the execute bit; the two libraries are `Mach-O ... dynamically linked shared library` |
| Load commands | every dependency is under `/usr/lib/` or `/System/Library/`, or is one of the two sibling libraries referenced as `@rpath/`, `@loader_path/` or `@executable_path/` + name; `libopenal.1.dylib` has install name `@rpath/libopenal.1.dylib` |
| LC_RPATH | only `@loader_path` or `@executable_path`; `bf2_client` must have at least one of them (the libraries are loaded from the same `Contents/MacOS` directory) |
| Links | no symlink for any of the four files, and no symlink at the destination |
| OpenAL Soft licence material | the notice, licence and every patch are regular files, and there is exactly one `openal-soft-*.tar.bz2`; `Resources/OpenAL-Soft` is replaced as a whole on every import |

`build-release.sh` then checks the bundle against the artifact: the four native
files by the SHA-256 record (signing rewrites them), and the files under
`Resources/OpenAL-Soft` byte for byte, with no file missing or extra.

The current OpenBF2 macOS build already satisfies the per-architecture rules:
`bf2_client` links `@rpath/libdice_py.dylib`, `libaidll.dylib` has install name
`@rpath/libaidll.dylib`, and the rpath is `@loader_path`. No absolute
build-machine path may remain (for example a Homebrew or `/opt` library, or an
rpath into the engine's build tree): such a client would run on the build
machine only.

Release builds require universal files. `-DSETUP_CLIENT_ALLOW_THIN=ON` exists
only for developer builds on a machine whose engine build is single-arch;
`build-dmg.sh` rejects such bundles, so they can never become a disk image.

## Producing the directory from the OpenBF2 release packages

OpenBF2's `Code/Build/package_release.py --platform macos-arm64` and
`--platform macos-x86_64` each produce `openbf2-macos-<arch>-client.zip`
containing `openbf2-macos-<arch>-client/{bf2_client,libdice_py.dylib,libaidll.dylib,...}`.
The release job merges the two legs into one directory. `libopenal.1.dylib` is
built universal by the engine's OpenAL Soft step and is copied, together with its
licence material, as it is:

```sh
mkdir client-universal
for item in bf2_client libdice_py.dylib libaidll.dylib; do
  lipo -create "arm64/openbf2-macos-arm64-client/$item" \
               "x86_64/openbf2-macos-x86_64-client/$item" \
       -output "client-universal/$item"
done
chmod +x client-universal/bf2_client
# openal/: the engine's OpenAL Soft output (universal library, notice, licenses/, source archive)
cp -R openal/libopenal.1.dylib openal/OpenAL-Soft-NOTICE.txt openal/licenses openal/openal-soft-*.tar.bz2 client-universal/
```

Both legs must come from the same OpenBF2 revision. The setup build records
nothing about the engine revision; the OpenBF2 release notes should state it.

To validate a directory without building the app:

```sh
mkdir -p /tmp/embed-check/MacOS   # the licence material goes to MacOS/../Resources/OpenAL-Soft
bash macos/embed-client.sh client-universal /tmp/embed-check/MacOS && rm -r /tmp/embed-check
```

## Runtime contract (what the setup app does with the client)

The client's side of this contract is OpenBF2's `docs/macos-write-paths.md`: the
directories it uses, every file it writes and what a launcher must and must not
do. The setup app follows it as described here.

- Launches `Contents/MacOS/bf2_client` with the command line of the start-up
  options: `+modPath mods/<mod>`, `+restart 1` (skip the intro movies, on by
  default), nothing for fullscreen (the engine's own default, as in retail) and
  `+fullscreen 0` for windowed mode, `+szx <w> +szy <h>` only when windowed and
  a size was given, `+playerName <name>` when a name was given. The online services ("Online services" on the launcher page): nothing for
  the retail services (the default); otherwise `+onlineProviderConfig <file>`,
  the provider file the engine reads itself (client and dedicated server; the
  engine passes it on when it restarts for a mod). OpenSpy and BF2Hub are presets
  the application carries, `core/providers/openspy.json` and `bf2hub.json`
  embedded at build time: each service at a fixed address (OpenSpy's own
  `*.openspy.net` names, BF2Hub's as its client resolves them; `*`, every other
  name, is the availability check's address and `eapusher` the stats web
  server's), written unchanged at every start to
  `<support root>/Setup/Provider-OpenSpy.json` and `Provider-BF2Hub.json`.
  "Other" takes the user's own provider file, kept as
  `<support root>/Setup/Provider-Other.json`. A provider file is JSON with
  `"schema": 1`, `"provider"` (a name of letters, digits, spaces, `-` and `.`, at
  most 64), a non-empty `services` object and optionally `"valid_to"`, a UTC time
  (`2026-11-27T18:00:00Z`) until which the file holds; without it, it holds for
  ever. Other top-level entries are not used, by the engine neither. A key of
  `services` is `*`, the fallback (a domain which replaces `gamespy.com` and
  `dice.se` in each name the engine looks up, at most 230 characters, or an IPv4
  address which takes every name), or one of the engine's retail host-name
  labels, case-sensitive: `available`, `ms14`, `master`, `gpcm`, `gpsp`,
  `gamestats`, `BF2Web`, `stage-net`, `natneg1` to `natneg3`, `eapusher`. A label
  takes precedence over `*`; its value is a dotted IPv4 address or a host name of
  at most 253 characters. The engine refuses a file with any other key or value
  and ends its start-up, so the setup checks every file the same way before it
  keeps it. The other provider's dialog takes the file from an `https` address or
  from the computer. Downloads are `https` only (redirects too), at most 64 KiB,
  with a 15-second limit. `Launch.txt` records the choice and where the other
  provider's file came from. A downloaded file which has run out is downloaded
  again at the next start (the old one stays in use when that fails); a file from
  the computer is only noted as out of date. A missing or invalid kept file opens
  the launcher instead of the direct start. The setup checks the format only, never
  the services, and the community services are not verified by OpenBF2.
  The launcher page
  also passes `+tutorialMessages 0` when "Show tutorial messages" is off (on
  passes nothing, so the profile's own setting applies; `+help` is never passed,
  since it prints the usage and ends the start-up). The Advanced
  Options dialog adds `+noSound 1`, `+multi 1`,
  `+wx <x> +wy <y>` (windowed only), on Windows
  `+skipDXCheck 1`, joining a server at start
  (`+joinServer <host> +port <port>`, with `+password <password>` when one was
  given: its own argument, never quoted by the app, double quotes dropped, as the
  engine's parser wants it), and a recorded demo, which replaces joining: a
  `.con` with its demo options is passed as `+demo <con>`; for a recording
  (`.bf2demo`) the launcher writes `<support root>/Setup/Demo.con` (`demo.demomode
  playback`, `demo.demofile <recording>`) when the game starts and passes that. The
  dialog lists the `.bf2demo` and `.con` files of the game folder's `Demos`
  (where the game records), the newest first, and has Choose… and Open Folder. The
  launcher is for the client: it offers no server switches (`+hostServer`,
  `+loadLevel`, `+gameMode`, `+maxPlayers`, `+ai`, `+config`, `+mapList`,
  `+rsconfig`, `+ranked`, `+dropDynamicSpawns`). Not offered either:
  `+playerPassword` (an account password would be stored in `Launch.txt` and
  visible in the process list), `+dedicated` and `+noStatusMonitor` (dedicated
  server only),
  `+playNow` (left out on purpose), `+widescreenHud` (the engine no longer has it: the widescreen HUD is automatic), `+lowPriority`, `+checkForPatch` and
  `+checkForAvailablePatch` (parsed, no effect),
  `+warmupLevel` (the setup's own) and `+help`/`+?` (usage only). Behind the lock of the options page
  the user may write the whole line instead; it is split on whitespace with
  double quotes kept together, and its `+modPath` mod must still be installed.
  Offered as `<mod>` is every directory below `mods/` of the generation which has a
  `mod.desc` and at least one level (`levels/<name>/info/<name>.desc`, or a
  non-empty `<importlevels>`); `xpack` only for an edition which installed
  Special Forces. The name shown is `<title>` of `mod.desc`, resolved through the
  English localization files if it is a key. Retail localization values use
  doubled ESC delimiters; these are removed from the displayed title. The choices are kept in
  `Setup/Launch.txt` (`name=value` lines, `mod=` first; see `src/launch.h`); no
  file of the game is written for them.
- The usual start of an installed game goes straight into the client, without
  a window; the Option key held while the app opens, the "Open this screen every
  time" choice of the launcher page, game data which did not pass the quick
  check, a missing client, missing keys or a client which did not exit with 0
  lead to the launcher page instead. When the client exits with 0 after such a
  direct start, the app quits with it.
- After a full verification, and right after an installation, the app records
  size and modification time of every manifest file in
  `Setup/Verified-<generation>.tsv`. Every start compares the files against
  that record in a fraction of a second (files below `mods/<mod>/settings/`
  only have to exist, as in the full check). When a file differs, is missing or
  is not a regular file, or the record is missing or unreadable, the launcher
  page opens with the note that the data has not been verified; nothing is
  hashed on its own. The full verification runs from "Verify Game Data…" on
  that page, writes the record again, and on failure offers the installation
  wizard to repair the data. The record is an integrity cache against
  accidental damage, not a defence against someone who can write the game data.
- Mods of the user live in `~/Library/Application Support/OpenBF2/CustomMods/<name>`,
  outside the generation, so a reinstallation keeps them. (Not `Mods`: the client's
  caches are in `mods/` of the support root, and a case-insensitive volume does
  not tell the two apart.) Whenever the launcher page is shown, the setup app makes a
  symlink `mods/<name>` in the generation for every directory of the library
  with a `mod.desc`, unless the name is taken there, and removes links of mods
  which left the library. The start-up verification tolerates symlinks directly
  in `mods/` and does not follow them. Checked on the engine side with client
  build mac-metal b39a681e: server and client ran `+modPath mods/<name>` through
  such a link (absolute target) and loaded a map. The client's compiled-effect
  cache of every mod except `xpack` is `mods/bf2/cache` in the support root, as
  in retail; a custom mod gets no cache directory of its own.
- Working directory: the verified game-data generation,
  `~/Library/Application Support/OpenBF2/GameData/1.50-<id>` (a complete 1.50
  tree: `mods/bf2/...`, `python/`, `pylib-2.3.4.zip`, DLL stand-ins, etc.). The
  generation is created by the user and stays writable by the user. For an
  existing installation ([existing-installation.md](existing-installation.md))
  the generation holds copies of its game files (`mods/bf2`, `mods/xpack`, `python/`,
  `admin/`, `pylib-2.3.4.zip`, no binary) and a link `mods/<name>` for every other mod
  of that installation. The client follows the links like any directory; what it
  saves below a linked mod's `settings/` lands in that installation, everything else
  it writes stays in the generation.
- Environment: the user's environment with `HOME` set to the home directory the
  setup app derived the support root from, so both sides look at the same files
  (a test home moves everything), and with `PYTHONPATH` and `PYTHONCASEOK`
  removed. No other variable is set.
- Support root `~/Library/Application Support/OpenBF2`: the setup app writes
  `Registry.con` (CD key lines, mode 0600; the client only reads it),
  `Profiles/BattleCommoDefaultUserSettings.con` and its own `Setup/` and
  `GameData/` directories. Everything else there belongs to the client
  (`Profiles/`, `FxNative/`, `mods/<mod>/cache/`, `screenshots/`, `logocache/`,
  `ProtectedData.key`); the setup app never deletes or replaces any of it, and
  nothing is written into the app bundle.
- The client writes into the generation: `Client.lock`, `RendDX9Rebuilt.log`,
  `settings/banlist.con` and saved settings below `mods/<mod>/settings/`. The
  app adds `OpenBF2Client.log` there: the client's standard output and error
  of the latest run, truncated at every start (the client has no log switch). Some of
  the latter are shipped files (`maplist.con`, `serversettings.con`: the save
  targets while no profile has redirected them). The start-up verification of a
  generation therefore tolerates extra regular files anywhere and changed files
  below `mods/<mod>/settings/`. The client deletes no shipped file, so every
  manifest file must still exist, every other one must be byte-identical, and a
  fresh installation is verified strictly before the client ever runs in it.
- The setup app never deletes or replaces a generation: an installation creates a
  new one and switches `Setup/Current.txt`. Old generations stay on disk.
- Voice chat: the setup app writes
  `Profiles/BattleCommoDefaultUserSettings.con` (four plain lines; see
  [voice-setup.md](voice-setup.md)) and requests microphone access itself. The
  client is a child process of the app bundle, so macOS attributes the
  microphone permission to "OpenBF2" and the game does not prompt
  mid-match. The bundle's Info.plist carries `NSMicrophoneUsageDescription`.
- Shaders: the client builds a map's shaders into its `FxNative` cache at the
  map's first load; the setup app does not pre-build them.
- The setup app holds `Setup/Install.lock` while the client runs, refuses a
  second Play and refuses to quit until the client exits, and shows a dialog
  if the client exits with a non-zero status. A clean quit must therefore exit
  with status 0.

## CI entry point

```sh
macos/build-release.sh client-universal /path/to/OpenBF2.dmg [build-dir]
```

Relative `OUTPUT.dmg` / `build-dir` arguments are resolved against the current
directory before anything is configured (CMake and `TMPDIR` only ever see
absolute paths). Configures a universal Release build with
`SETUP_CLIENT_ARTIFACT` and the thin override off, builds, runs `ctest` with the opt-in owner/media tests cleared
from the environment, runs `build-dmg.sh` (ad-hoc signing unless
`SETUP_SIGN_IDENTITY` is set), verifies the image and writes `<dmg>.sha256`.
Build prerequisites on the runner: Xcode Command Line Tools, CMake 3.24+, the
Boost headers (1.86 or newer, found by CMake or given as `SETUP_BOOST_ROOT` in
the environment of the script), and a Rust toolchain with the `aarch64-apple-darwin` and `x86_64-apple-darwin`
targets whose dependencies are already vendored/cached (the Rust build runs
`--offline --locked`). Notarisation is not part of the script; see
[distribution.md](distribution.md).

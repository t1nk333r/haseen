# Plan 218: Plain text everywhere a person reads it

## Status

- **Priority**: P2
- **Effort**: M
- **Risk**: LOW. Strings, prose and their tests change; no logic, IPC,
  config key or plugin manifest field does. The one behaviour change is the
  browser picker's row label, which loses its icon (below).
- **Depends on**: 109 (the keyed-by-English catalogs), 088 (the Security
  panel)
- **Category**: copy, i18n
- **Planned at**: 2026-12-06, owner decision (below)
- **State**: DONE 2026-12-07 (branch `polish/text`)

## Decision (owner, 2026-12-06)

The owner asked for "/unslop rewrite and redisgne and give me a polished
shell akin to omarchy". Asked which job they meant (a polish pass against
Omarchy, a redesign of selected surfaces, a full shell rewrite, or
unslopping the text), the owner answered "all 4". This plan is the text
part. The other three run in parallel as plans 219 to 221, and this plan
leaves their files alone: haseen.lock, haseen.osd, haseen.polkit,
haseen.notifications and haseen.pager (plan 221), the bar `Widget.qml` files
and `share/haseen/shell/Bar*.qml` (plan 220), and
`share/haseen/shell/Haseen/Widgets` and `PanelPopup.qml` (plan 219).

The rules applied are the `/unslop` ones the owner ran: no em dashes; no
"not just X but Y"; no AI vocabulary; "is" and "has"; no filler or hedging;
sentence-case headings; no decorative emoji; straight quotes; no chatbot
phrases; bold lead-ins only when they end in a full stop and add detail;
say what a thing does, not how it feels; active voice where the actor
matters; one idea per sentence; whole sentences.

## Problem

A read-only audit of the repository (2026-12-06, on 43ffde43) counted, in
the text people read:

- 41 keys with an em dash or a curly quote in `share/haseen/i18n/en/shell.json`
  (the audit counted 38 em-dash keys and 3 curly-quote keys; rechecked on
  02bb006e with a Python scan of the catalog: 41 keys in all);
- about a dozen em dashes in `bin/` output: the first line of
  `haseen --help` (`bin/haseen:50`), `usage()` text in
  `bin/haseen-update-haseen:44` and `bin/haseen-upload:37`, ten hints and
  results in `bin/haseen-wooting-doctor`, one in `bin/haseen-wooting:81`, and
  the browser picker's row label (`bin/haseen-browser-scan:617`);
- the `haseen.security` panel's copy, the densest prose in the tree:
  passive voice that hides the actor (haseen, or the terminal helper),
  "may" as a hedge, and nominalised jargon ("executable-byte attestation",
  "selected usage evidence", "not installed evidence");
- passive messages with a hidden actor elsewhere: omaconnect's nine "That X
  was refused", its "Pairing timed out or was rejected", battery's "The
  suspend is called off.", and the recorders' "The recorder had to be
  killed; the video may be damaged";
- the README's tagline lead-ins ("Clean.", "Light.", "Knows your machine.")
  and its passive Secure Boot and theme sentences;
- six prose em dashes in `docs/` and two in the agent skill;
- menu labels in two casings: about 56 rows in Title Case and a dozen
  haseen rows in sentence case.

## Changes

### Shell strings

Every change goes through the English key, so each one is a new key with a
new Arabic value in `share/haseen/i18n/ar/shell.json`, written in the same
Modern Standard Arabic as plan 109 (Latin product names, Western digits).
`tools/i18n.py extract` regenerated the English catalogs and
`tools/i18n.py check` passes (output below). The two plural keys (the
keybind sheet's search field and Todoist's rate-limit message) carry all
six Arabic forms.

`haseen.security` (every safety meaning kept, several made more explicit):

| Before | After |
|---|---|
| Installed packages and shared key trust may remain when a source is unavailable. Cached source policy is not executable-byte attestation. | When a source is unavailable, its installed packages and shared key trust can stay on this computer. A cached source policy does not verify the bytes of installed programs. |
| Exposure unknown: local configuration may listen beyond loopback. No enablement, initialization, binding or firewall change is performed. Authentication may be required. Stop has no confirmation prompt. | haseen cannot tell which addresses this service listens on, and its local configuration can listen beyond loopback. haseen does not enable or initialize the service and does not change its bindings or firewall rules. The action can ask for authentication. Stop has no confirmation prompt. |
| Adds a machine-wide CA trust anchor. This can allow certificates issued by this CA to be trusted for interception. … The terminal requires the full SHA-256 fingerprint typed; no GUI setting or --yes bypasses it. | Adds a CA trust anchor for the whole machine. Programs that use the system's trust store then trust every certificate this CA issues, which lets whoever holds its key intercept their encrypted traffic. … The terminal asks you to type the full SHA-256 fingerprint, and no setting in this panel and no --yes skips that. |
| Machine-wide CA trust change. The terminal re-inspects current bytes and requires the full typed SHA-256 fingerprint for trust; foreign/modified removal is refused. | This changes which CAs the whole machine trusts. The terminal inspects the certificate's current bytes again and trusts it only after you type its full SHA-256 fingerprint. It refuses to remove an anchor that haseen did not add or that has changed. |
| Continuing only opens a terminal or requests the verified client. It does not prove completion. The CLI revalidates and may refuse; no --yes is passed. | Continue only opens a terminal or starts the verified client. It does not show that the action finished. The command checks everything again and can refuse. haseen never passes --yes. |
| The selected tool is not executed or prefilled. The terminal revalidates usage and shell evidence and may refuse. | haseen does not run the selected tool or type it into the shell. The terminal checks the usage and the shell again and can refuse. |
| No help or shell action is authorized without selected usage evidence. | Choose an entrypoint with verified usage first. Until then, haseen offers no help or shell action. |
| Only literal local addresses; no DNS or probes. Loopback is local-only. Non-loopback and wildcard exposure requires terminal confirmation. Runs in that terminal until stopped with Ctrl+C. | Enter a literal local address. haseen does no DNS lookups or probes. A loopback address is reachable only from this computer. The terminal asks you to confirm any other address, including a wildcard. The helper runs in that terminal until you stop it with Ctrl+C. |
| Loopback only — accessible from this workstation. | Loopback only. Only this computer can reach it. |
| Network exposure — other machines may reach this endpoint. The terminal requires exposure confirmation. | Exposed to the network. Other machines can reach this endpoint, and the terminal asks you to confirm the exposure. |
| Launch requested — completion has not been checked. / Opened in terminal — completion has not been checked. … | Launch requested. haseen does not check whether it finished. / Opened in a terminal. haseen does not check whether it finished. … |
| Review — nothing has run yet | Nothing has run yet |
| Preview — no changes made | Preview (no changes) |

and twenty more in the same files (`IncludeMissing.qml`, `ToolDetail.qml`,
`ToolRow.qml`, `Overview.qml`, `ServiceDetail.qml`, `Panel.qml`,
`CertificateForm.qml`, `EndpointForm.qml`, `QuickActions.qml`,
`Preview.qml`), all listed with their Arabic in the diff of
`share/haseen/i18n/ar/shell.json`. "Evidence" stays where it names the
recorded data haseen checks (the panel's own term in `docs/vapt.md`); where
a plain word exists it went: "Prerequisite evidence unavailable" is now
"Prerequisites not verified", "No capability evidence" is now "Capability
not verified", "(not installed evidence)" is now "(this does not prove it is
installed)". The "may" that stays in the panel is in
"The action can ask for authentication" and "can refuse": each states a
real possibility the panel cannot know in advance, not a hedge.

The menu's Security rows (`haseen.menu/MenuModel.js:275`) say "Previous
snapshot. haseen is reading the installed status again."

Other plugins:

- Todoist: eleven key-help rows become whole sentences ("Space completes the
  task.", "x deletes it. Enter or y confirms, and n cancels."), its error
  messages lose their dashes, and `Service.qml:99` says "Todoist rejected the
  API token. Paste a current one in the panel's settings."; the delete prompt
  uses straight quotes.
- VPN: the four filter placeholders say "Press / to filter countries" (or
  locations); the NetworkManager, Windscribe, Mullvad and NordVPN messages
  lose their dashes.
- omaconnect: exit status 64 is `haseen-kdeconnect` refusing a malformed
  request before KDE Connect or the phone sees it
  (`bin/haseen-kdeconnect:92,226,231,246`, each `|| exit 64` after an
  argument check). The brief asked to name the phone in "That X was refused",
  but the phone never refused anything here, so the nine messages say what
  happened: "The ring request was invalid", "The address was invalid"
  (`haseen.omaconnect/Model.js:295-303`). The pairing watchdog fires after
  30 s (`Service.qml:424`) whether the phone said no or never answered; it
  now says "The device did not accept pairing within 30 seconds".
- battery: the disarm notification names the actor: "haseen cancelled the
  suspend." (`haseen.battery/BatteryLogic.js:251-253`).
- prayers: its own English/Arabic pairs in `Model.js` ("Detected from your
  connection. Confirm it.", "At this latitude the times use a nearer latitude
  or an estimated Asr."), both halves edited.
- keybinds: the sheet's search field says "Search %1 bindings".
- launcher and menu: `Search "%1"` and `No matches for "%1"` with straight
  quotes.
- clipboard's settings form (`manifest.json` `previewMaxBytes`, which
  `tools/i18n.py` does not collect): "The pane describes entries larger than
  this and never decodes them. It also cuts decoded text at 64 KiB, because
  it lays the text out."

### Kept

- The agents panel's "Let's make something cool" and "Make something cool".
  haseen ports that surface from Omarchy 4.6 (plan 205), whose own strings
  are `agents.letsMakeSomethingCool` "Let's make something cool" and
  `agents.makeSomethingCool` "MAKE SOMETHING COOL"
  (`git show v4.6.0-rc2:default/i18n/en/shell.json`, lines 115 and 43; used at
  `shell/plugins/agents/Panel.qml:1879,2371`). The owner wants Omarchy's look,
  so these stay Omarchy's words.
- Placeholder dashes for a missing value (weather `Panel.qml:209,224,654`)
  and title joins built in code (`Model.text(id) + " — " + …` in
  `haseen.security/ServiceDetail.qml:12`, the media line in
  `haseen.omaconnect/Model.js:287`). Neither is a sentence.
- `bin/haseen-mobile-status:85` prints `idevice: UDID NAME — TRUST`, a
  device listing, not prose; `tests/test-mobile.sh:268` asserts the format.
- En dashes in numeric ranges ("1024–65535", "1–64", "p1–p4").
- Functional glyphs: moon phases, ✓, ✕, ★, the arrows in the Todoist key
  help.
- Every string in the files plans 219 to 221 own (above), and the vendored
  `wootingd` daemon's own messages (a Rust program under the wooting plugin,
  not `bin/` output).
- `plans/`: historical records, out of scope.

### Menu labels

Rule (owner's brief, recorded here): rows haseen shares with Omarchy's menu
keep Omarchy's casing, which is Title Case ("Set From Image", "Stop
Screenrecording", "Network Speed Test":
`/usr/share/omarchy/default/omarchy/omarchy-menu.jsonc:106,144,178`, pacman
`omarchy 4.5.0-3`) with Omarchy's few sentence-case rows kept as Omarchy
spells them ("With no audio", "Set one", "Show all", "Clear all": lines
149, 171-173). Every other haseen row follows the same Title Case, so the
menu reads as one. Eleven haseen rows changed: Arrange Widgets, Installed
Services, Installed Tools, Local Actions, Next Background, Open Panel,
Screen Off, Screen On, Status and Sources, Text Effects (ttfx), VAPT
Workstation. Product names keep their own spelling ("haseen", "omp") and the
lower-case "low", "mid", "high" stay as Omarchy writes them. Menu ids do not
change, so `share/haseen/i18n/ar/menu.json` (keyed by id) keeps its labels;
the VAPT row's description changed and has a new Arabic value. The docs and
the skill that name these rows follow.

### bin/

- `haseen --help` opens with "haseen is a CachyOS/Arch desktop on Hyprland
  and Quickshell." `bin/haseen` is a global path for
  `tools/affected-tests.sh`, so CI runs the whole suite on this pull
  request.
- `haseen update haseen --help`, `haseen upload --help` ("Upstream has
  disabled uploads", no shouting caps), `haseen wooting` and every hint and
  result of `haseen wooting doctor` lose their dashes.
- The browser picker's labels drop the decorative emoji and the dash:
  "Chrome (Work)" instead of "🌐  Chrome — Work"
  (`bin/haseen-browser-scan:617`). The `icon` field of each entry is
  unchanged, so nothing that reads it breaks; no shell surface showed it
  apart from inside the label (`haseen.browser-picker/Overlay.qml:214` and
  `Panel.qml:379` show `label`). Fuzzy search counts "(" as a word start
  (`haseen.browser-picker/Model.js:297`).
- The recorders' notification (`notify.json`) says "haseen force-stopped the
  recorder. Check the video for damage." (and "the file" for audio).

### Prose

- README: the tagline lead-ins describe the thing ("Layers.", "One thin
  bar.", "Memory use.", "Plugins, written with AI.", "A keybinding sheet.",
  "Upgrades in place.", "Hardware quirks."); "a clean, low-resource desktop"
  is "a desktop"; `haseen secureboot setup` enrolls the keys and haseen
  fetches the backgrounds, instead of passives; "teaches coding agents to do
  this safely" names what the skill teaches.
- `docs/architecture.md:206,219,610` and `docs/vapt.md:107,693` lose their
  prose em dashes; `share/haseen/agents/skills/haseen/vapt.md:73` too. The
  two empty-cell dashes in `docs/architecture.md` tables stay.

## Rejected

- Keeping Omarchy's "That X was refused" wording with the phone named: the
  code shows haseen's helper refuses, so naming the phone would be false.
- "Review: nothing has run yet" as the review heading: the unslop rules keep
  colons for lists and examples. The panel header already says where the
  user is.
- Sentence case for every menu row: it would rename dozens of rows haseen
  shares with Omarchy, against the owner's wish for Omarchy's look.
- Removing the browser entries' `icon` field: the scanner's JSON is an
  interface the picker's tests read (`scan.test.sh`), and dropping it is not
  needed to clean the label.
- Rewriting comments: out of scope; tests grep some of them.

## Verification

Commands run on 2026-12-07 on this branch (counts below):

- `tools/i18n.py extract` (1588 shell, 294 menu, 87 notify strings) and
  `tools/i18n.py check`: "catalogs fresh and complete for en, ar".
- A Python scan of `share/haseen/i18n/en/{shell,menu,notify}.json` for
  em dashes and curly quotes: 0 keys (41 before).
- `node share/haseen/shell/plugins/haseen.browser-picker/tests/model.test.js`
  42 passed; `scan.test.sh` 27 passed (with a new check that no label holds
  its icon, and one that no label has empty brackets).
- Offscreen renders: `tests/test-vapt-security-ui.sh` run with a 400 ms step
  and a `grabToImage` per step (a scratch copy, not committed), 123/123
  passed; the review page ("Nothing has run yet", the exposure line, the
  Continue line), the certificate form (the whole-machine trust warning) and
  the stale-snapshot note were read in the frames.
- Tests whose exact-string assertions changed: test-vapt-security-ui,
  test-vapt-ui-adversarial, test-vapt-panel-conformance, test-battery,
  test-launcher-providers, test-capture-upload, test-wooting, and the VPN and
  browser-picker model tests. No assertion was removed.
- The affected selection is `all` (bin/haseen is global), so CI runs the
  whole suite. Locally the 86 test files every other changed path selects
  ran in three chunks: 9648/9651 checks passed. The three failures: two
  assertions still held the old text (test-adopted-tools' browser shim
  labels, test-wooting's "another owner"), fixed, after which
  test-adopted-tools passed 249/249 and test-wooting 298/298; and
  test-menu-back's IPC socket path was past 108 bytes from the worktree
  (not a regression), 34/34 from a short bind mount.
- `tools/lint.sh`: "lint OK". `tools/check-docs.sh`: "check-docs OK".

## Owner steps

None. The Arabic for the new keys is machine-made, like the rest
(`share/haseen/i18n/ar/provenance.json`); a native reader can check it with
the other strings.

## Found, not changed

On the Security panel's tool review, `Panel.qml:164` builds the intent copy
for any source that is not a service, certificate or client from the
endpoint branch, so the tool-run review in the test fixture shows the file
server's lines ("Serves only this file …"). That is logic, not text, and is
left for its owner (plan 088's area).

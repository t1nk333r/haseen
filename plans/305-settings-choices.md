# Plan 305: a setting with fixed choices is picked from a list, not typed

## Status

- **Priority**: P2
- **Effort**: S
- **Risk**: LOW. A new optional manifest field; a manifest without it reads
  and validates as before. Choices only change how the Settings panel edits
  a value: `haseen plugin settings` and the plugins themselves read the same
  values as before.
- **Depends on**: 096 (haseen.settings, adopted), 236 (its form and save),
  247 (its Escape and Back questions), 304 (haseen.show-desktop)
- **Category**: shell
- **Planned at**: 2026-12-18, owner request
- **State**: DONE 2026-12-18 (`tests/test-adopted-tools.sh`,
  `tests/test-shell.sh`, `tests/test-compat.sh`; the affected selection)

## Request

The owner, 2026-12-18, right after turning on plan 304's corner: "setting
need a popover button". Asked which they meant, they chose "Dropdown for
choices": in the Settings panel, a setting with fixed choices (Show
Desktop's corner, Stage Manager's edge) gets a button that opens a list to
pick from, instead of typing, for every plugin that declares choices.

Before this plan the manifest could not say which values a setting takes.
A setting declared `{type, default, description}` only
(`share/haseen/shell/plugin.schema.json`, `plugin_check` in
`share/haseen/shell/lib/plugin.sh`), so the panel's field for
haseen.show-desktop's `corner` was a text input
(`plugins/haseen.settings/SettingField.qml`), and the five corners lived
only in its description.

## Design

1. **The contract.** A setting may declare `choices`: a non-empty list of
   the only values a `string`, `number` or `integer` setting takes. An item
   is a value of the setting's type, or `{value, label}` to show a label
   instead. `plugin_check` refuses `choices` on other types, an empty or
   non-array list, an item of another type or with other fields, a repeated
   value, and a default that is not one of them. The schema says the same.
2. **The panel.** `Model.fields` gives each field its choices as
   `{value, label}` rows (`choiceRows`; a bare value is its own label), and
   `Model.parseField` refuses a value outside them ("expects one of the
   listed choices"), which `Panel.stage` uses for every edit. `SettingField`
   shows a field with choices as a button with the value's label and a
   chevron. A click, Space, Enter or Down opens the list under it; Up and
   Down move, Enter, Space or a click picks and stages the value, and
   Escape closes the list before the panel's own Escape sees the key. The
   row of the default says "default". Picking stages the edit like typing
   does, so Save, Reset and the unsaved-changes questions (plans 236, 247)
   are unchanged.
3. **The list opens in place**, growing the field, as haseen.prayers'
   dropdown does (`plugins/haseen.prayers/PrayerDropdown.qml`): a second
   popup window would break the panel's focus grab.
4. **Built-in settings with a closed set declare it**, taken from the set
   their description already names: show-desktop `corner`, stage `edge`,
   the `placement` of background, capture, captures, clipboard, emoji,
   imagepicker, launcher, menu, themepicker and themegen, background
   `transition`, battery `criticalAction`, capture `mode`, `target`,
   `audioFormat` and `shape`, omarr `density`, screensaver `style`,
   themegen `scheme` and `source`, the gestures' click method, drag, middle
   button, swipe range and every gesture action, seven prayers settings,
   and pager `stacking`, `timeFormat`, `displayMode` and `avoidFullscreen`.
5. **Omarchy plugins get it too.** Omarchy's schema marks such a setting
   `"type": "enum"` (or `select`) with `options`, as the owner's installed
   plugins do (koi-screensaver `scene`, nothing-glass `styleMode` with
   `{label, value}` items, and others). Both adapters
   (`Compat/Manifest.js` `omarchyChoices`, `plugin.sh` `omchoices`) turn
   the options into `choices` only when every option is a value of the
   setting's type, none repeats and the default is among them. Any other
   list leaves the setting typed as before, so an upstream list can never
   make a plugin invalid. On luna, 10 of the owner's Omarchy plugins gain
   lists this way, and `haseen plugin list` shows every plugin in the same
   state as before.

## Rejected

- **A popup window for the list**: it would take the keyboard from the
  panel's focus grab (the reason PrayerDropdown opens in place).
- **Inferring choices from the description**: prose is not a contract.
- **Choices for open sets** such as calendar `weekStart`, sysusage `gpu` (a
  DRM card name), weather `units` (empty allowed) and vpn
  `preferredBackend`: the panel would refuse values the plugin accepts.
- **Making `haseen plugin settings` enforce choices**: it writes values for
  every plugin, including Omarchy ones it adapts, and refusing an existing
  value there could strand a config. The panel enforces them; the plugin
  stays the judge of what it reads.
- **Translated labels for built-in choices**: the values are the words the
  descriptions use, and manifests are not translated.

## Evidence

- `tests/test-adopted-tools.sh`: the model units (`choiceRows`,
  `choiceFor`, `parseField`) and a real-engine run of the panel with QtTest
  events. It covers a button without a text field, a click opening three
  rows in place, Escape closing the list and not the panel, Space, Down,
  Down and Enter staging `off`, a labeled choice showing `Small` and
  staging `1`, and a value outside the list refused.
- `tests/test-shell.sh`: `haseen plugin validate` refuses a default outside
  the choices and a choice of the wrong type, and passes a labeled list.
- `tests/test-compat.sh`: the `me.enum` fixture: options become choices,
  labels kept, flat settings too, and loose, mixed, repeated and
  multiselect lists left alone; the shell's adapter agrees with the CLI's
  (172 checks before this plan, 179 after).
- Every built-in manifest passes `plugin_check`.

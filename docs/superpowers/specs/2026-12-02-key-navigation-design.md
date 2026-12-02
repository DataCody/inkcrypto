# InkCrypto key navigation design

## Goal

Make every existing touch target usable from the X4 Pro side keys, without
changing touch behaviour. `OK` activates the focused target exactly as a tap
would. Home remains the host's exit control.

## Normal dashboard

The dashboard has one linear focus order, matching the visible reading order:

1. The four watchlist asset rows.
2. The chart asset selector.
3. The chart timeframe tabs, from 1H through 1Y.
4. The refresh-interval button.
5. The Refresh button.

`up` and `down` move to the preceding or following target. At either endpoint,
the focus remains there. Focus has a thin, monochrome outline that is distinct
from the ordinary button border. `ok` dispatches the same hit identifier used
by the matching touch target, so existing selection, timeframe and refresh
logic remains the sole action implementation.

There is no focus on launch. The first `down` focuses the first target and the
first `up` focuses the final target; until then, `ok` retains its refresh role.

## Asset picker

When an asset picker is open, focus is a row within the current ten-item page.

- `up` and `down` normally move one row.
- At the first row, another `up` loads the preceding page when one exists and
  places focus on its final row.
- At the final available row, another `down` loads the next page when one
  exists and places focus on its first row.
- Two presses in the same direction within 450 ms turn to the adjacent page
  from anywhere in the list. A press that already turned a page ends the
  gesture so the following press starts a new one.
- `ok` selects the focused asset using the existing swap/chart-selection logic.

The picker continues to support all current touch actions, including its PREV,
CANCEL and NEXT buttons.

## Input safety

The host can issue press, release and repeat events for one physical side-key
press. Use `clock:millis()` to time picker presses. A release records the end of
the press without moving focus. Ignore explicit repeats and duplicate
same-direction presses less than 250 ms apart without a release. If the
millisecond clock is unavailable, single presses and boundary paging still work.

Unknown keys remain handled with no action. `ok` retains its current global
refresh behaviour only while no keyboard focus exists; once focus is visible,
it activates the focused control. This preserves existing OK-to-refresh
behaviour at launch.

## State and implementation boundaries

`main.lua` owns keyboard focus and translates keys to existing semantic hit
actions. `renderer.lua` accepts the focus identifier and draws the focus
outline; it does not make state changes. The bundled `index.lua` is regenerated
after source changes. No preferences are persisted for focus.

## Verification

Extend the fake-host app test to cover: initial OK refresh; ordinary dashboard
focus movement; OK activation for each target category; duplicate/release
suppression; picker movement, endpoint page changes, and keyboard selection.
Run the existing Lua unit suite after bundling. A later real-device pass must
record the exact key strings emitted by the target Licorice build.

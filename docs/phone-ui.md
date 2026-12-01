# Phone UI notes

The Android app hosts the real LearnHarness web UI in a WebView and injects
`mobile.css` + `mobile.js` at phone width. The rule for both files: **no new
colours, gradients, shadows or fonts** — only layout, size, spacing and
behaviour, expressed with the app's own CSS variables.

## Menus were hanging off-screen

`computeMenuPlacement` (components/menu-shell.tsx) computed the vertical axis
carefully (flip + 60vh cap) but treated the horizontal axis as "align to the
anchor edge". Menus carry their own fixed width (`w-[22rem]`, `w-72`), so on a
392px screen a right-aligned menu started left of the viewport and ran off the
right: roughly a third unreachable.

Fix: the placement now measures the menu's rendered width, clamps the left edge
into `[EDGE, viewport - EDGE - width]`, and returns `maxWidth` so a fixed-width
body shrinks instead of overflowing. Desktop geometry is unchanged when the
menu already fits. Pinned by `tests/menu-shell-pure.test.ts`.

## Scrolling on chat and quiz

Two independent scrollers are stacked as siblings: the transcript
(`role="log"` → inner content div) and the dock overlay at the bottom.

Measured at 392×830 with a quiz open, before the fix:

| | px |
|---|---|
| transcript height | 770 |
| dock block | 765 (y 65→830) |
| **transcript actually visible** | **5** |

`dockHeightBudget` handed the dock every spare pixel of the column. That is
correct for a tall desktop window and wrong on a phone: the quiz buried the
conversation, so there was nothing to scroll.

Fix: below 760px the budget reserves a **transcript floor** (34% of the column)
before sizing the dock, so the dock scrolls internally and the conversation
stays visible and swipeable. Desktop passes a floor of 0 and is byte-identical.
Pinned by `tests/dock-height-floor.test.ts`.

Touch behaviour (`mobile.css`):

```css
[data-session-surface] [role="log"],
[data-session-surface] [role="log"] > *,
[data-dock-scroll-area],
[data-dock-viewport] { -webkit-overflow-scrolling: touch; touch-action: pan-y; }
[data-session-surface] [role="log"] > * { overscroll-behavior-y: contain; }
[data-dock-scroll-area] { overscroll-behavior-y: auto; }  /* hand overflow back */
```

The last rule is the finger equivalent of the desktop wheel hand-off: at the
edge of the quiz you keep swiping and the conversation moves.

## Settings could become unscrollable

`settings-dialog.tsx` locks the content column while a menu is open, driven by a
mount/unmount counter. A menu that unmounted without its close event — section
switch, error boundary, route change mid-press — left the counter above zero and
the column stayed scroll-dead for the rest of the dialog. The lock now also
checks that a `[data-lh-menu]` element is actually present and releases the
counter when none is, so a lost event cannot wedge scrolling.

## Verifying

`lh-mobile/` holds the audit harness: Camoufox at 392×830, `hasTouch`, with the
injected CSS/JS, measuring geometry, hit-testing and computed styles. Screenshots
land in `lh-mobile/shots/`. Visual review is mandatory — a numeric pass is not
enough.

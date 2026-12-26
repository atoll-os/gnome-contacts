# A GNOME app with Priel: the pattern

How Contacts takes in [Priel](https://github.com/atoll-os/priel), written so that the next app can do the same.

## Order of the commits

1. Fixes and changes that need only GTK and libadwaita, one commit each. Most of what makes an app good on a phone is
   here: the bottom bar, the empty pages, the sections, the order of the fields.
2. One commit with the build option.
3. One commit per Priel widget, or per place it is used in.

Then the app without Priel is a complete app, and each commit can be offered upstream by itself.

## The build option

`meson_options.txt`:

```meson
option('priel', type: 'feature', value: 'auto',
```

`meson.build`: `priel_dep = dependency('priel-0', version: '>= 0.0.9', required: get_option('priel'))`. In
Vala add `-D HAVE_PRIEL` to the arguments and use `#if HAVE_PRIEL`; in C a `config.h` entry does it. A package passes
`-Dpriel=enabled`: with `auto` a missing build dependency would drop the touch parts silently.

Keep the `#if` in few places. In Contacts a class of its own has the gestures (`contacts-row-touch.vala`, built only
with Priel), and the list only makes one per row and tells it whom the row shows.

## Vala

Priel installs its bindings (`priel-0.vapi`, `priel-0.deps`) since 0.0.3. Meson passes `--pkg priel-0` for the
dependency by itself, so the target only needs `priel_dep`. Ask for at least that version: an older Priel is found too,
and valac then says "Package `priel-0' not found".

## Widgets

| For | Nest | Mind |
| --- | --- | --- |
| Swipe and menu on a row | `PrielContextBin` > `PrielSwipeBin` > row, as the child of the list item | give the list the class `flush-rows` |
| Menu of a row | `menu-model` when the row is bound, again in `setup-menu` | an empty model means no gesture: `setup-menu` is then never emitted. For "no menu" set an empty `GMenu`, not `null` |
| Swipe actions | new `PrielSwipeAction` objects in bind; `null` when the row cannot do it, and in a selection mode | a later change of the item (a number arrives) has to set them again |
| Jump to a section | `PrielSectionSheet`, made and presented when a header is tapped | it takes the `PrielPinnedHeader` and a `GtkExpression` for the text of a key; it scrolls and moves the focus itself |
| Buttons in the header bar | the class `priel-touch` on the `AdwNavigationSplitView` | see below |
| Staying header | `GtkScrolledWindow` > `PrielPinnedHeader` > `GtkListView` | a button in the header works in the staying one as well |
| Pull to refresh | `PrielRefreshView` > `GtkScrolledWindow` | `refresh-requested` activates the action that the menu and the keys use; `enabled` only while there is something to fetch; `refreshing` follows the work |

### Buttons for a finger

`priel-touch` makes the buttons of all header bars below a widget 44 px large and leaves their looks alone.

- The widget must have no class of its own, since a breakpoint for `min-width: 600sp` replaces them all by `wide`.
- Blueprint has no value for a list of classes in a setter. Make that breakpoint in code.
- Call `Priel.init ()` in `startup`, or the first window has no style for it.
- A dialog is not below that widget. Contacts gives the class to `visible-dialog` while that
  widget has it: look again when the classes of the widget change, or an open dialog keeps the wrong size.

### The right item

A list gives its rows to other items when it scrolls, jumps or is filtered, also while a swipe settles or a menu is
open. The wrong item here is a message to the wrong person.

- The item's stable id is the target of the action. The handler uses only that and never asks the row.
- Every bind makes **new** action objects. `priel_swipe_action_set_action_target ()` on an object that stays in the bin
  is safe since 0.0.3 for a swipe that was let go, but while the finger is down the new target counts, and the swipe is
  about another person than the one it began on. A new object ends that drag.
- A menu closes when its row gets another item (`priel_context_bin_popdown ()`). Setting the model of an open menu
  replaces it under the finger.
- `touch-test` has a test for each. Both fail when the target is changed in place and the menu stays open.

Rules that held:

- No swipe does what cannot be taken back. A quick jerk of 30 px counts as a swipe
  ([priel#27](https://github.com/atoll-os/priel/issues/27)), so a swipe never calls: it opens a message that still has to
  be sent. `touch-test` looks at the actions on both sides of a row.
- Everything a swipe does is in the menu too, and on the page the row opens. `touch-test` checks the first.
- The actions are window actions with the item's id as target. Swipe, menu and buttons share them.
- A mouse does not swipe, and that is right. Do not set `allow-mouse-drag` in the app.
- If the work is done in the background and answers at once, hold `refreshing` for a second. A spinner that flashes up
  looks like a failure.

## Building blocks to share

These need no Priel and are written to be copied: the bar with two
to four labelled buttons (`ReachBar` in `contacts-reach.vala`), and the search and "+" that move to the bottom edge
with a breakpoint (`contacts-main-window.blp`). When a second app needs one of them, it belongs in Priel.

## Tests

- `meson test` with `-Dpriel=enabled` and with `-Dpriel=disabled`.
- Build the widgets' test from the program's sources without `main.vala` (`tests/meson.build`), and keep what a row
  offers in static functions: they can be tested without a window and without an address book.
- An app that opens a URI scheme needs a handler: the test registers one in an `XDG_DATA_HOME` of its own.
- See it: the installed build in a `debian:sid` container under Xvfb, at 360x780 with `GDK_SCALE=2`, light and dark,
  with invented data and a `HOME` of its own for every run.
- A real swipe: `finger-test` runs `touch-test` in `mutter --headless` and has a virtual touchscreen
  (`tests/finger.vala`). Wait until the window is active before it goes fullscreen, or no touch arrives.
- Swipe and pull with a mouse there: preload a library that wraps `priel_swipe_bin_new ()` and
  `priel_refresh_view_new ()` and sets `allow-mouse-drag`. Many wheel steps up at the top count as a pull.
- Large text: `gtk-font-name=Adwaita Sans 16` in `settings.ini`. `gtk-xft-dpi` does nothing under Xvfb.
- Right to left: GTK takes the direction from the locale. `LC_ALL=ar_EG.UTF-8` with that locale built; `LANGUAGE`
  alone changes the words only.
- Names for a screen reader: `GTK_A11Y=atspi`, and a walk through the tree with `Atspi` from Python.
- meson does not see a changed `.blp` in Contacts, because its Blueprint target has a directory as output. Build from
  scratch after editing one.

## Package

`atoll/contacts` in [atoll-os/atoll](https://github.com/atoll-os/atoll): the fork at a pinned commit with Debian's own
`debian/` of the same release, plus `libpriel-0-dev` as build dependency and `-Dpriel=enabled`. `dh_shlibdeps` then
adds the dependency on `libpriel-0-0`. Two things are easy to miss:

- `libpriel-0-0` is not in Debian. Its package has to be released before the app's.
- Debian's rebuild `51.0-1+b1` sorts after `51.0-1+atoll1`. The app belongs in Atoll's apt pin
  (`atoll/archive/atoll-builds.pref`), or Debian's build replaces it.

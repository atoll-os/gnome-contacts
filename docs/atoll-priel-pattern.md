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

`meson.build`: `priel_dep = dependency('priel-0', required: get_option('priel'))`. In Vala add `-D HAVE_PRIEL` to the
arguments and use `#if HAVE_PRIEL`; in C a `config.h` entry does it. A package passes `-Dpriel=enabled`: with `auto` a
missing build dependency would drop the touch parts silently.

Keep the `#if` in few places. In Contacts a class of its own has the gestures (`contacts-row-touch.vala`, built only
with Priel), and the list only makes one per row and tells it whom the row shows.

## Vala

Priel ships a GIR file and no vapi ([priel#23](https://github.com/atoll-os/priel/issues/23)), so `src/meson.build` makes
one:

```meson
priel_gir = priel_dep.get_variable('prefix') / 'share' / 'gir-1.0' / 'Priel-0.gir'
priel_vapi = gnome.generate_vapi('priel-0', sources: priel_gir, packages: [ 'gtk4', 'libadwaita-1' ])
```

- The target needs `priel_vapi` *and* `priel_dep` as dependencies, and `--vapidir` with the build directory: without
  that valac says "Package `priel-0' not found".
- When Priel ships its vapi, this becomes `--pkg priel-0`.

## Widgets

| For | Nest | Mind |
| --- | --- | --- |
| Swipe and menu on a row | `PrielContextBin` > `PrielSwipeBin` > row, as the child of the list item | give the list the class `flush-rows` |
| Menu of a row | `menu-model` when the row is bound, again in `setup-menu` | an empty model means no gesture: `setup-menu` is then never emitted. For "no menu" set an empty `GMenu`, not `null` |
| Swipe actions | new `PrielSwipeAction` objects in bind; `null` when the row cannot do it, and in a selection mode | a later change of the item (a number arrives) has to set them again |
| Staying header | `GtkScrolledWindow` > `PrielPinnedHeader` > `GtkListView` | a button in the header works in the staying one as well. In 0.0.2 a list at its start does not follow the keyboard or `scroll_to ()` ([priel#24](https://github.com/atoll-os/priel/issues/24)) |
| Pull to refresh | `PrielRefreshView` > `GtkScrolledWindow` | `refresh-requested` activates the action that the menu and the keys use; `enabled` only while there is something to fetch; `refreshing` follows the work |

### The right item

A list gives its rows to other items when it scrolls, jumps or is filtered, also while a swipe settles or a menu is
open. The wrong item here is a call to the wrong person.

- The item's stable id is the target of the action. The handler uses only that and never asks the row.
- Every bind makes **new** action objects. Priel 0.0.2 keeps the object of a swipe that was let go and reads its target
  after the animation. `priel_swipe_action_set_action_target ()` on an object that stays in the bin would change whom that
  swipe calls. A new object also ends a drag that is still going on.
- A menu closes when its row gets another item (`priel_context_bin_popdown ()`). Setting the model of an open menu
  replaces it under the finger.
- `touch-test` has a test for each, and both fail when the target is changed in place and the menu stays open.

Rules that held:

- Everything a swipe does is in the menu too, and on the page the row opens. `touch-test` checks the first.
- The actions are window actions with the item's id as target. Swipe, menu and buttons share them.
- A mouse does not swipe, and that is right. Do not set `allow-mouse-drag` in the app.
- If the work is done in the background and answers at once, hold `refreshing` for a second. A spinner that flashes up
  looks like a failure.

## Building blocks to share

These need no Priel and are written to be copied: the letter dialog (`contacts-letter-dialog.vala`), the bar with two
to four labelled buttons (`ReachBar` in `contacts-reach.vala`), and the search and "+" that move to the bottom edge
with a breakpoint (`contacts-main-window.blp`). When a second app needs one of them, it belongs in Priel.

## Tests

- `meson test` with `-Dpriel=enabled` and with `-Dpriel=disabled`.
- Build the widgets' test from the program's sources without `main.vala` (`tests/meson.build`), and keep what a row
  offers in static functions: they can be tested without a window and without an address book.
- An app that opens a URI scheme needs a handler: the test registers one in an `XDG_DATA_HOME` of its own.
- See it: the installed build in a `debian:sid` container under Xvfb, at 360x780 with `GDK_SCALE=2`, light and dark,
  with invented data and a `HOME` of its own for every run.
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

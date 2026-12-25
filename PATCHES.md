# Atoll's patches to GNOME Contacts

`atoll-51` is upstream's [gnome-contacts](https://gitlab.gnome.org/GNOME/gnome-contacts) tag `51.0`
(the version in Debian sid) plus the commits below, rebased onto every upstream tag. Atoll builds it
as the Debian package `gnome-contacts` (`atoll/contacts` in [atoll-os/atoll](https://github.com/atoll-os/atoll)).
Every commit is written to go upstream; offering one there is done by hand, not by an agent.

| Commit | From | Needs Priel | State |
| --- | --- | --- | --- |
| type-set: Find a label in every language | Atoll | no | carried |
| phones: Take invisible characters out of numbers | Atoll | no | carried |
| Call and write to a contact | Atoll | no | carried |
| app: Don't select the name of an opened contact | Atoll | no | carried |
| chunk-sorter: Phone numbers before email addresses | Atoll | no | carried |
| contact-editor: Less in the way of a new number | Atoll | no | carried |
| main-window: Focus an opened contact's call button | Atoll | no | carried |
| contact-list: Sections by letter, jump to one | Atoll | no | carried |
| main-window: Say what to do when nothing is there | Atoll | no | carried |
| main-window: Search and add at the bottom | Atoll | no | carried |
| Sync the online address books on request | Atoll | no | carried |
| contact-list: Items have an accessible name | Atoll | no | carried |
| build: Add an option for Priel | Atoll | yes | carried |
| contact-list: Swipe, menu and staying letters | Atoll | yes | carried |
| contact-list: Pull down to sync | Atoll | yes | carried |
| Update German translation | Atoll | no | carried |
| docs: Describe Atoll's changes | Atoll | no | stays here |
| contact-list: Keep gestures with their contact | Atoll | yes | carried |
| contact-list: Jump right to the letter | Atoll | no | carried |
| docs: List the two new patches | Atoll | no | stays here |
| build: Use the Vala bindings that Priel installs | Atoll | yes | carried |
| docs: Priel 0.0.3 | Atoll | no | stays here |
| contact-list: A swipe writes, it never calls | Atoll | yes | carried |
| selection: Nothing is selected at the start | Atoll | no | carried |
| app: Save a number for another app | Atoll | no | carried |
| contact-editor: Start in the name at once, too | Atoll | no | carried |
| contact-list: Keep the right letter at the top | Atoll | yes | carried until [priel#44](https://github.com/atoll-os/priel/issues/44) is solved |
| Menus as a sheet in a narrow window | Atoll | yes | carried |
| contact-list: Swipe to delete, with undo | Atoll | yes | carried |
| main-window: Undo above the bottom bar | Atoll | no | carried |
| main-window: Save or add a contact | Atoll | no | carried |
| Update German translation (second time) | Atoll | no | carried |
| docs: Atoll's common patterns | Atoll | no | stays here |
| main-window: One toast for all deletions | Atoll | no | carried |
| app: Stay until everything is deleted | Atoll | no | carried |
| Update German translation (third time) | Atoll | no | carried |
| docs: How contacts are deleted | Atoll | no | stays here |
| style: Buttons for a finger | Atoll | no | carried until [priel#50](https://github.com/atoll-os/priel/issues/50) is solved |
| main-window: "Save" in every language | Atoll | no | carried |
| main-window: One word in the toast at large text | Atoll | no | carried |

What they change and why is in [docs/atoll-mobile.md](docs/atoll-mobile.md). With `-Dpriel=disabled`
Contacts builds and works without [Priel](https://github.com/atoll-os/priel).

`meson test` covers the labels (`test-type-set`), the numbers (`test-phones-chunk`), the sections
(`basic-test`) and, with Priel, what a swipe and the menu of a row offer, that no swipe calls,
that both stay with the contact that was touched, that "Undo" works as long as it can be seen, and
that the title at the top belongs to the contacts under it (`touch-test`, partly only with a display).

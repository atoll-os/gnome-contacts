# Contacts on a phone

One page on what Atoll changes in GNOME Contacts 51 and why. Measured at 360x780 logical pixels in
German, with invented contacts; the pictures are on the `media` branch.

## What gets in the way

| On a phone I want to | Contacts 51.0 |
| --- | --- |
| call somebody | impossible: a number is text, there is no button for it anywhere |
| write to somebody | e-mail only, from a small button in a row |
| know which number is the mobile | in a translated Contacts the label is missing, and the editor shows the first label of the list ("Assistant") |
| find somebody | one section, "All Contacts", for the whole list; search and "+" at the top edge |
| act on a contact in the list | a long press starts a selection, with buttons cut to "Exportie…" and "Verknüp…" |
| add a number | the editor asks for the e-mail address first; every empty field carries a "Label" row |
| start | an empty address book and a search without a result are both an empty page |

Also: the page opens with the name selected, and the list opens with its first header cut off.

## What changes

| Change | With | Second way | On a desktop |
| --- | --- | --- | --- |
| Call, Message and E-mail for the contact: a bar at the bottom edge of the page; with several numbers a sheet asks which | libadwaita | the buttons in each number's row | the same buttons under the name |
| Swipe a row towards the end to write a message, as in Calls | `PrielSwipeBin` | context menu; contact page | a mouse does not swipe |
| Swipe a row towards the start to delete the contact, as in Calls and Clocks | `PrielSwipeBin` | context menu; contact page and its menu | a mouse does not swipe |
| The main menu and the contact's menu are a sheet in a narrow window, without "Keyboard Shortcuts" | `PrielMenuSheet` | - | popover in a wide window |
| Long press opens a context menu: Call, Message, E-mail, Favorite, QR code, Select, Delete | `PrielContextBin` | contact page and its menu; Select button | right click, Menu key |
| Sections by letter, favorites first; the header stays while its rows pass | GTK; staying: `PrielPinnedHeader` | - | the same |
| Tap a letter to choose another from a sheet with 48 px keys | `PrielSectionSheet` | search, scrolling | click, or Tab and Enter |
| Search and a blue "+" at the bottom edge while the window is narrow | libadwaita | Ctrl+F, Ctrl+N, typing | at the top, as before |
| Pull down to sync the online address books | `PrielRefreshView` | "Sync Address Books" in the menu, F5, Ctrl+R | menu and keys |
| The editor asks for the number before the e-mail, starts in the name, and shows a label only for a field with content | libadwaita | - | the same |
| A page that says what to do when there is nothing | libadwaita | - | the same |
| A tapped contact file (`.vcf`) opens here. A sheet shows what is in it, and nothing is saved before "Add" | libadwaita | "Import From File…" in the menu | the same, as a dialog |
| Calls can hand over a number that nobody has yet (action `new-contact-data`, as in Purism's Contacts): the editor opens with it | - | "+" and typing it | the same |

Call and Message show only when an app opens `tel:` and `sms:`. The sync is offered only while an address
book is enabled that can sync; the server is asked, and what it sends arrives as it always does.

**Deleting**: a deleted contact is hidden at once, and really deleted only when the toast with "Undo" is off the screen.
Contacts that are deleted while the toast shows share it: it counts them, starts its time again, and "Undo" brings all of
them back. Closing the window ends the wait: what is still waiting is deleted before the app ends, what was brought back
stays. If the app is killed while the toast shows, the contacts are still there.

**Files from others**: a contact file can come from anybody, so another process reads it, for a minute at most.
Up to 32 MB and 10,000 contacts are taken. A contact without an end is left out and counted; markup is shown as text;
marks that turn the direction of the text are taken out. Every contact is added as a new one, nothing that is there is
changed. Folks shows contacts with the same e-mail address as one, though: a card with the address of somebody you know
puts its number on that person's page. The sheet says so before anything is added, and says when the name is taken.

**Scrolling**: a row that scrolls by asks no file and no other process, and makes no widgets. What it took before,
in instructions of the main thread for each row that gets another contact, with 500 invented contacts and Priel 0.0.9:

| | million instructions | |
| --- | --- | --- |
| before | 6.6 | |
| the apps for `tel:`, `sms:` and `mailto:` are asked for once | 6.0 | until an app comes or goes |
| the menu is made when it opens | 0.5 | the popover stays with the row |
| the list of the Priel demo, to compare | 0.4 | |

New swipe actions for every contact take 0.02 of that and stay: they are what keeps a swipe with its contact.
A picture is read once, shrunk to the pixels it is shown at and kept, up to 16 MB for all. Before, the same flings read
over a thousand, each in a process of its own. `tests/scroll-bench/scroll-bench.sh` measures this, also on a phone, with
an address book of its own that is thrown away.

Without Priel (`-Dpriel=disabled`) the list has no swipe, no pull, no staying header and no jump to a letter, the
buttons in the header bar have their usual size, and a long press or right click starts a selection as in 51.0.
Everything else is there.

## Left out

- **A letter strip at the edge**: 27 targets of 20 px beside a scrollbar and the shell's back swipe. The sheet does
  the same with full-size keys and works from the keyboard.
- **The editor as a sheet**: it is already a page of its own with Cancel and Save. A sheet that a downward drag
  closes would lose what was typed. The keyboards were right (`input-purpose` is set for numbers, addresses, names).
- **`PrielSelectionGesture`**: long press belongs to the menu; "Select" is in it.
- **A floating "+"**: not a GNOME pattern; the bottom bar holds it.
- **Swipe to call**: a quick jerk of 30 px counts as a swipe ([priel#27](https://github.com/atoll-os/priel/issues/27)),
  Atoll's Calls dials a `tel:` link at once, and a call can't be taken back. Calling is a button or a menu item.

## Pattern for the next app

See [atoll-priel-pattern.md](atoll-priel-pattern.md).

# A prototype of a screen

## Where

Inside the real page, if there is one: with its route, its frame, its styles and its real components. A layout
looks different beside the real header. If only the components exist, make a new page with them. If there is
neither, make one HTML file that opens with a double click and loads nothing from the net. For a screen that is
not a web page, do the same with its own means, such as a key that switches.

## Three layouts

They differ in what stands where: what is seen first, how the entries are arranged, where the actions are.
Describe each in one sentence without a colour, a size or a distance. If two sentences say the same, it is the
same layout twice. Give each a letter and a name that says what it is, such as `A table`, `B columns by day`,
`C list beside details`.

All three show the same content and offer the same actions. Otherwise the user compares the content.

## The content

Invented, but such that it could be real: names, amounts and dates as this project has them, no "Item 1". Mail
addresses end in `example.com`. It goes in where the page gets its data, so that nothing asks a server.

| Set | What it holds |
|---|---|
| `usual` | as much as on a normal day |
| `long` | the longest names and texts that the project allows, and one long word without a space |
| `missing` | no picture, no text, no date, a zero |
| `many` | several hundred entries |
| `none` | nothing |

## The switch

A narrow bar at the lower edge that is clearly no part of the design. It says `Throwaway prototype:` with the
question, and switches the layout and the content set. The page keeps room for it, so that it covers nothing.

The choice stands in the address, such as `?layout=b&content=many`. Then every view can be opened directly, by the
user and by a script, and survives a reload. If the server builds the page, it reads the same address.

## Try it

**Start it.** Choose a free port that is not the project's usual one, because the user's own server may have that:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/prototype.sh" start <tree> <port> -- <the project's start command, with this port>
```

It waits until the port answers; `PORT` is set too. `stop <tree>` ends it. A single file needs no server.

**Take pictures** at two widths, a wide one and a phone's, such as 1280 and 390. Save them in
`<tree>/.prototype/`, which git ignores. One script that opens every address costs less than a browser tool call
for each. Let it also print for every view what can be measured: errors on the page, sideways scrolling, texts
that are cut off, how many entries are visible without scrolling, and whether the bar with your question is there.

Use the driver that the project has, else one installed beside the pictures (`npm install --prefix .prototype
<driver>`, through the script), else the session's browser tools. A driver often looks only for the browser of its
own version. So give it the path of an installed one. This prints them all, so don't search for them yourself:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/prototype.sh" browsers
```

If no browser works, read what the server sends, and say in the report that nobody has looked at it yet.

**Look at them:** each layout with `usual` at both widths, and with `long`, `missing` and `many` at the width where
the numbers are worse. Repair a mistake, such as an overlap, an error or a missing style. What follows from the
layout itself is a finding, such as a table that doesn't fit on a phone: leave it as it is, and write it down.

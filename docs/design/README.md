# Elio's interface: direction A, "Console"

> The design system in use is the `/design` page of the application (outside production) and `app/helpers/components_helper.rb`. This folder keeps the first mockups, for the record. Their pages are in French.

Chosen on 2026-10-31 among three mockups, as the reference for the redesign of the interface.

![Direction A](direction-a.png)

## Principles

- **Sidebar**: logo, ⌘K search, navigation, server groups with their size, account at the bottom.
- **Fleet**: 4 figures (online, to watch, critical, security updates), filters on one line (groups as chips, system, state, search), a dense table: state, server (name and `user@host`), system, 24-hour CPU curve, memory and disk gauges, updates (security ones included), public ports, notes.
- **Server page**: breadcrumb, header (name, state, group, technical summary, actions), tabs with counts. Overview: 3 figures (CPU, memory, disk), a 24-hour curve with its threshold, exposed ports; on the side, "To handle", System, History.
- Taken from direction C: the "To handle" list, and the suggested ufw rules to copy.
- **Light and dark**: colour tokens as CSS variables (`input.css`), the dark theme is designed, not an automatic inversion.

## Data display rules

- A state colour (good / warning / critical) is **never alone**: always an icon and a label.
- Gauges: a grey track of the same tone, a neutral fill, orange above the warning threshold, red above the critical one.
- Curves: a 2 px line, discreet (grey) in the lists, coloured only on the server page; dashed thresholds.
- Values are written in the normal text colour, never in the colour of the series.

## Build the mockups again

```sh
cd docs/design/mockups && python3 gen.py
bundle exec tailwindcss -i docs/design/mockups/input.css -o docs/design/mockups/out.css
```
(`gen.py` generates the 3 directions; only the pages of A are kept here. `out.css` is not versioned: build it before opening the pages.)

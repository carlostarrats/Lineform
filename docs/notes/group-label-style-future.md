# Group labels: one shared style (parked)

Noted 2026-12-04. Don't build this until Carlos asks for it.

## Problem

The small gray labels above groups of controls use different styles from menu to menu. They all do the same job: they label the group of controls under them. So they should look the same, on **iPhone and Mac**.

What we know on iPhone:

- "Themes" in the Styling sheet uses a custom size, semibold, secondary ink: `LineformiOS/Styling/StylingSheet.swift` ~line 307, `themeTitleFontSize`.
- "File name" in Export & Print uses `.caption`, medium weight, tertiary ink: `LineformiOS/Menu/ExportPrintSection.swift` ~line 126.
- "HEADINGS / EMPHASIS / LISTS / LINKS & IMAGES" in Markdown Basics is all caps. iOS most likely adds these capitals on List section headers: `LineformiOS/Menu/BasicsSection.swift`.
- Also check Font, Page limit and every other group label.

Mac: the same kind of labels still need to be listed and checked.

## Plan

1. Make one shared label modifier on each platform: same size, weight, colour and capitalization.
2. Use sentence case everywhere ("Themes", "File name", "Headings"). It fits the calm, editorial look better than all caps.
3. Where a List section header adds capitals, turn them off with `.textCase(nil)`.
4. Check that the spacing above the first label still lines up on each page.
5. Once it ships, re-capture the portfolio screenshots that show these menus.

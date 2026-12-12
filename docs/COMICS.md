# Comic projects in the shared Flutter editor

Proposed design for Android and iOS. A comic is one gallery item that reopens on the last edited page. The artist works on a horizontal desk of separate sheets, can look back at the previous sheet with one tap, and can recolor a recurring character across the book.

## The drawing desk

Choose **Comic** in the gallery creation dialog, choose a paper size (including the existing Comics presets), and start drawing on page 1. The proposed first version uses one paper size and left-to-right order throughout a book. Each sheet has its own bounds and layer stack.

```text
Tablet, fitted view

       previous sheet       active sheet        next sheet
          ┌──────┐       ┌─────────────────┐     ┌──────┐
          │      │       │                 │     │      │
 brushes  │ art  │       │    page 12      │     │ art  │   layers
          │      │       │                 │     │      │
          └──────┘       └─────────────────┘     └──────┘
                          ‹   12 / 48   ›
```

The neighboring sheets are cropped previews across a narrow gutter. On a portrait phone, give the fitted page the available width. Neighbors come into view during a turn. Place the compact page control above the bottom tool dock, clear of the size and opacity rail. On either screen, arrows turn one page even when zoomed in. Give the arrows accessible Previous page and Next page labels and announce the page number on arrival.

- **Draw.** Stylus contact paints only on the active sheet. Clip a stroke that crosses its edge. Preserve configured finger drawing, pinch, rotation and canvas pan inside the sheet. Accept a turn after the current stroke finishes. Keep the last camera for recently visited pages so checking a detail on the previous page takes two taps round trip.
- **Browse.** Drag horizontally from the page control or a gutter to slide the sheets side by side. A slow drag settles on the nearest page. A flick can pass several previews. Tap a visible neighbor to bring it to the center. Show previews during travel and enable drawing once the settled page is editable.
- **Jump and organize.** Tap **12 / 48** to open Pages, a virtualized thumbnail grid in a phone sheet or tablet side panel. Highlight the current sheet, offer a page-number field for long jumps, and tap a thumbnail to resume drawing. **Add page** inserts a blank sheet after the selection. At the end of the desk the forward control becomes **Add page**. Put duplicate, move to position, and undoable delete in the page menu. Keep at least one sheet in a comic.

## A recurring color

On page 1, create a linked color layer named **Jacket**, choose red, and paint the jacket. On page 12, choose **Use comic color → Jacket** in Layers and paint a different pose. The two layers can sit at different depths and have different visibility. An ordinary red sign on either sheet stays red when the jacket changes.

Pick the Jacket layer on either page and open Colors. Show **Jacket · Comic color** and an explicit **Recolor across pages** action. Preview on the active sheet while dragging the picker. Applying blue updates the book's Jacket definition in one undoable edit. Preserve brush coverage, translucent edges, and each layer's opacity. Undo restores red everywhere, including pages opened later.

Keep named colors under stable book-level IDs. A linked page layer references one ID and stores its own sparse coverage, using the existing linked-paint compositing rule. Renaming a color preserves the reference. Deleting a page or a layer leaves its book color available. Adding a blank page offers existing colors on demand and allocates tiles only when painted.

## Storage and page-turn cost

Use a versioned comic project kind with a stable book ID, ordered stable page IDs, a selected page ID and a color table. Store page artwork in independently addressable revisions. A single shared Flutter drawing surface edits the active page using the existing 128 px sparse tiles. The animation store currently validates and reads dormant tiles on open. A comic needs a page index that supports windowed reads and positional jumps without opening every page manifest.

| Operation | Proposed work |
| --- | --- |
| Open or jump | Read the book header, the relevant page-index block and selected page. Decode active artwork off the input path. |
| Scroll quickly | Build only the visible preview strip/grid cells. Keep a byte-bounded preview cache, coalesce requests and discard obsolete completions by page ID and request generation. Hydrate only the settled destination. |
| Draw and save | Snapshot changed tiles on the active page. Commit the page revision before publishing its reference in the book index. Bound pending saves and history by bytes. If a save fails, retain the dirty page, show retry, and keep the last committed version recoverable. |
| Reorder or duplicate | Update index blocks for order changes. A duplicate gets a fresh page ID and initially references immutable artwork, with changed tiles written separately on edit. |
| Recolor | Commit the color definition once. Key derived previews by artwork and palette revision. Regenerate visible previews on demand, resolve current colors for export, and leave unopened artwork on disk. |
| Undo and redo | Keep a bounded comic-session history. Associate paint edits with a stable page ID and reveal that page when undone. A book-color edit changes its definition once. Retain referenced revisions until pending writes and undo entries release them. |

No fixed page-count cap is proposed. Storage capacity bounds book length. Page resolution, populated tiles and layer count determine the cost of editing one sheet. A book with thousands of pages should consume roughly the same editing memory as a short book with an equally complex active page. Navigation requests, grid cells and preview textures all need explicit bounds. Start work on page turns, edits and lifecycle events.

## Delivery and acceptance

1. **One vertical slice.** Create a comic in the Flutter gallery, draw on three sheets, browse, jump, save, and reopen on the selected page. Ship page-level persistence and the single editable surface together. Exercise interrupted saves, rapid turning with a dirty page, and a damaged page that must remain recoverable without blocking healthy sheets.
2. **Book editing.** Add insertion, duplication, move, delete, undo and linked comic colors. Verify the Jacket example across nonadjacent pages after reorder, duplicate, save/reopen and Undo/Redo. Compare alpha at translucent edges and pixels on ordinary layers. Confirm recoloring reads and writes zero unopened page tile files.
3. **Exchange and device checks.** Round-trip an editable comic between the Flutter hosts with order, IDs, layer stacks and color links intact. Give comic packages an explicit supported version. Export the current page or sequentially render ordered PNG pages, keeping one page resident for export. Verify existing still and animation projects continue to open and save.
4. **Scale gate.** Compare 10-page and 10,000-page fixtures sharing the same active artwork, with painted pages near both ends. On Android and iOS measure cold open, first visible preview, settled-page readiness, peak memory, tile reads and pen frame times. Fling past 100 pages and jump directly to the last. Verify skipped pages request zero full-resolution tile decodes, memory plateaus over repeated trips, and active strokes meet the same frame budget as the equivalent standalone drawing. Repeat with a densely painted page to distinguish page complexity from book length.

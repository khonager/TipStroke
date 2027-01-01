# Prototypes

For a shared canvas, use **New drawing** and switch to **Canvas view → Prototype** inside the editor. Choose the standalone format below only for a spatial storyboard with independent landscape layouts.

In Drawings, choose **Gallery options → Standalone project → Prototype · linked pages**. Set a name and the pixel dimensions of one screen. Open **Prototypes** directly in Drawings to see the existing boards and create another one. With **Group by category** enabled, each board appears under **Prototypes**. Tap its cover to open it directly, or tap the section heading for the whole group. Drawing selection, stacks, export and trash continue to operate on drawings only. Prototypes are local to this app installation. Exporting a drawing exports that drawing alone. Keep the installation and its local data until a whole-project backup is available.

## Sketch and connect

- Choose **Draw** for the selected screen. Each screen opens in the regular drawing editor with its own layers, pixels and recording. New pages inherit the start page’s layer names and stacking order for that layout. Later changes to layers on an existing page stay on that page.
- Use **+ Page** to add a screen. Drag a card to position it, drag the background to pan, and pinch or scroll to zoom. Zoom into a card to draw. Pinch out beyond the fitted drawing or use the editor’s back arrow to save and return. On desktop, use Ctrl or Command with the wheel to zoom out in the drawing editor.
- The page number opens a list. Use **Page options** to rename, reorder, duplicate, set a start page or delete a page. A flag marks the start. Deleting a page removes links to it. If it was the start, the first remaining page becomes the start.
- In **Links**, drag a rectangle over a drawn button and choose the destination. Select the rectangle to move it, resize from the corner, change its destination or delete it. The most recently added overlapping link wins.
- **Play prototype** starts at the flagged page. Tap a linked region to navigate, use the back arrow for previous screens, and close with ×. The player keeps the last 64 page visits. Following a cycle never stacks drawing editors.
- The rotation button on the board adds or selects an independent layout with swapped dimensions. Draw it and make links separately. Rotate in Play to see the authored layout. Where one is missing, **Rotated preview** turns the original image and maps taps back to the original buttons. It does not reflow the drawing.
- Turning the device follows the new orientation on the selected card, in Play and while drawing. When the other layout exists, the editor saves and closes the current drawing before opening it. Without another layout, only the view turns. Ink and link edits still belong to the original page. A turn does not create a page or rotate its saved pixels. Finish active edits and lift the pen before changing layouts.

## Storage and verification

Each page layout is a separate drawing. Stable page IDs, board positions, start page and normalized button rectangles are saved in an atomically replaced index. Adding an alternate upgrades the index from version 1 to version 2. The 4 MiB limit applies to index metadata. The page list has no fixed page-count limit.

Only the opened page enters the editor. The overview loads up to 36 visible saved covers, each at most 144 pixels per edge. More distant views show lightweight outlines. The player loads one image at up to 2048 pixels per edge and releases it on navigation. These preview bounds do not resize saved artwork.

For a quick check, create three screens, draw a different mark on each and connect them in a loop. Return to Drawings, reopen the prototype, play through all three and go back. Confirm a second layout uses independent marks and only a missing layout shows the rotated-preview label.

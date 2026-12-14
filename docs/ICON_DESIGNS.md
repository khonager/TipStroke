# Icon designs

## Draw and share

Open **Gallery options → Icon legend** or **Canvas actions → Icon legend**. Choose a control by name or number. **Draw icon** opens the regular editor on a separate 240 × 240 px square. The 20 px Stabilized round tip gives a line about 2 px wide when displayed at 24 px. Leave about 20 px of space around the edges.

Go back to save your editable draft. The preview shows the marks at 64, 24 and 19 px. Only the opacity of visible artwork is used. Paper is excluded. Erase to make a hole. White paint counts as ink.

- **Apply icon** changes that symbol everywhere on your device. **Restore original** or **Use official design** removes the local override and keeps your draft.
- **Save PNG** or **Share PNG** exports the draft independently of the applied icon. The transparent PNG contains white artwork. View it on a dark background.
- **Export drafts** lets you select multiple icons. One exports as a PNG. Two or more export as a ZIP containing numbered PNGs. Share the file with the creator and include your preferred public credit in your message. Keep the filenames intact.
- **Contenders** shows entries included in app updates. Search the legend by name, number, contributor or update label. **Use locally** tries a contender on your device. **Final** shows the creator’s official choices even if you have a personal override.

Nothing is uploaded automatically. Personal drafts and overrides stay in the application support directory across updates. Export files before uninstalling the app.

## Prepare a release

The creator decides which submitted PNGs to include and which design becomes official. Each build bundles the images and catalog in `flutter_lab/assets/icons/`. No server, submission endpoint or voting service is involved.

1. Unzip any shared set. Review the PNGs and agree with the artist on public credit and permission to distribute the design.
2. Run the following from the repository root for each PNG you want to include. Substitute the actual filename, title, public credit and round.

```sh
python3 tools/icon-contenders.py add ~/Downloads/tipstroke-008-duplicate.png \
  --name "Offset sheets" --credit "Artist name" --update "Round 2"
python3 tools/icon-contenders.py list
```

The filename supplies the stable icon ID. The tool copies the image under a unique name and adds its entry at the front of the catalog. Labels, credit and update text appear in the app. A new contender leaves the current default unchanged.

3. When you have made a decision, use **one** of the following commands. The first example picks the bundled Twin pages design. The second keeps the original drawing as the final design. The third reopens the round.

```sh
python3 tools/icon-contenders.py choose duplicate twin-pages.png
python3 tools/icon-contenders.py choose duplicate original
python3 tools/icon-contenders.py reopen duplicate
```

4. Run `./tipstroke test`. Review the legend, the chosen icon in its actual toolbar and the selected and disabled states. Commit the updated catalog and PNGs together. Users receive the entries and official defaults in the next build. A local override still takes priority until the user restores the official icon.

New controls use `TipIcon` for standard symbols or `StudioIcon` for custom glyphs. Append new entries to `legendIcons` to preserve the existing public numbers. Keep glyph IDs stable because drafts and release choices use them.

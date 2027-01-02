# Archived application modes

Room Builder and its paper crafting workspace are the active application. Files in this directory are retained source/assets, not shipped content. The app starts at `/room-builder`.

`inventory.json` records every moved path and the runtime dependency closure retained under `lib/`. The original router and asset manifest are preserved alongside it. Some older geometry, pipeline-save compatibility, gridcraft data types, and UI helpers remain active because Room Builder imports them.

To restore an experiment, copy its files back to the original paths listed in the inventory, restore any dependencies/tests/assets, add its route deliberately, and run analysis/tests. Do not blindly replace the current router or pubspec with the snapshots. Archived source keeps its original imports for this purpose and is excluded from analysis, test discovery, and the Flutter asset bundle.

`tool/craft_content/seed_legacy.dart` is the one-time catalog import used before replacing the handwritten definitions. Its output is frozen revision 1; it is provenance, not an ongoing content generator.

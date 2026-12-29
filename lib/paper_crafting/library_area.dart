import '../ui/game/side_workspace.dart' show workspaceGradient;
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import 'library.dart';

/// Standalone library workspace, opened from the room's left-side tabs.
class LibraryArea extends StatefulWidget {
  const LibraryArea({
    super.key,
    required this.world,
    required this.onClose,
    this.transparentBackground = false,
    this.initialCraft,
    this.onReaderChanged,
  });
  final RoomBuilderController world;
  final VoidCallback onClose;
  final bool transparentBackground;
  final String? initialCraft;
  final ValueChanged<bool>? onReaderChanged;

  @override
  State<LibraryArea> createState() => LibraryAreaState();
}

class LibraryAreaState extends State<LibraryArea> {
  final _library = GlobalKey<CraftLibraryState>();
  Future<void> closeBook() async => _library.currentState?.closeBook();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: widget.transparentBackground
          ? null
          : workspaceGradient(const Color(0xff20362f)),
    ),
    child: DefaultTextStyle(
      style: const TextStyle(
        fontFamily: 'Roboto',
        color: Colors.white,
        fontSize: 14,
      ),
      child: CraftLibrary(
        key: _library,
        world: widget.world,
        initialCraft: widget.initialCraft,
        onReaderChanged: widget.onReaderChanged,
      ),
    ),
  );
}

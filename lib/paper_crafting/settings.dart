import 'package:flutter/material.dart';
import '../room_builder/controller.dart';

class PaperCraftSettings extends StatelessWidget {
  const PaperCraftSettings({super.key, required this.world});
  final RoomBuilderController world;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) {
      final balance = world.paper!.balance;
      Widget slider(
        String label,
        double value,
        double min,
        double max,
        int steps,
        void Function(PaperEconomy, double) set,
      ) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$label · ${value.round()}'),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: steps,
            onChanged: (v) => world.editPaper((e) {
              set(e, v);
              return null;
            }),
          ),
        ],
      );
      return ListView(
        padding: const EdgeInsets.all(16),
        shrinkWrap: true,
        children: [
          slider(
            'Friend work',
            balance.friendWork,
            100,
            2000,
            19,
            (e, v) => e.balance.friendWork = v,
          ),
        ],
      );
    },
  );
}

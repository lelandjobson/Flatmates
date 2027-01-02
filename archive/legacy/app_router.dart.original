import 'package:go_router/go_router.dart';

import '../gridcraft/blueprint.dart';
import '../screens/asmr_split_view.dart';
import '../screens/asmr_view.dart';
import '../screens/cards_debug_view.dart';
import '../screens/craft_room_view.dart';
import '../screens/dev_routes_screen.dart';
import '../screens/gesture_system_view.dart';
import '../screens/legacy_crafting_screen.dart';
import '../screens/loading_screen.dart';
import '../screens/main_menu_screen.dart';
import '../screens/intro_screen.dart';
import '../screens/intro_crafting_view.dart';
import '../screens/mixed_3d_crafting_view.dart';
import '../screens/book_view.dart';
import '../screens/craft_assembly_view.dart';
import '../screens/craft_model_preview_view.dart';
import '../screens/landscape_tiles_debug_view.dart';
import '../screens/protoplane_concept_view.dart';
import '../screens/expression_lab_view.dart';
import '../screens/movement_lab_view.dart';
import '../screens/craft_editor_view.dart';
import '../screens/dynamic_grid_puzzles_view.dart';
import '../screens/mixed_crafting_view.dart';
import '../screens/blueprint_examination_view.dart';
import '../screens/grid_puzzle_view.dart';
import '../screens/puzzle_editor_view.dart';
import '../screens/tool_animation_view.dart';
import '../screens/papercut_puzzles_view.dart';
import '../screens/test_3d_map_view.dart';
import '../screens/flatgram_view.dart';
import '../screens/tilewalk_view.dart';
import '../screens/line_puzzle_view.dart';
import '../screens/pipeline_crafting_view.dart';
import '../screens/room_builder_view.dart';
import '../screens/unfold_crafting_view.dart';

/// Swap between '/dev-routes' and '/' to start at the dev menu or title screen.
const kInitialLocation = '/dev-routes';

final router = GoRouter(
  initialLocation: kInitialLocation,
  routes: [
    GoRoute(
      path: '/unfold-crafting',
      name: 'unfold_crafting',
      builder: (context, state) => const UnfoldCraftingView(),
    ),
    GoRoute(
      path: '/room-builder',
      name: 'room_builder',
      builder: (context, state) => const RoomBuilderView(),
    ),
    GoRoute(
      path: '/protoplane-concept',
      name: 'protoplane_concept',
      builder: (context, state) => const ProtoplaneConceptView(),
    ),
    GoRoute(
      path: '/pipeline-crafting',
      name: 'pipeline_crafting',
      builder: (context, state) => const PipelineCraftingView(),
    ),
    GoRoute(
      path: '/dev-routes',
      name: 'dev_routes',
      builder: (context, state) => const DevRoutesScreen(),
    ),
    GoRoute(
      path: '/',
      name: 'loading',
      builder: (context, state) => const LoadingScreen(),
    ),
    GoRoute(
      path: '/main-menu',
      name: 'main_menu',
      builder: (context, state) => const MainMenuScreen(),
    ),
    GoRoute(
      path: '/intro',
      name: 'intro',
      builder: (context, state) => const IntroScreen(),
    ),
    GoRoute(
      path: '/intro-crafting',
      name: 'intro_crafting',
      builder: (context, state) => const IntroCraftingView(),
    ),
    GoRoute(
      path: '/gesture-system',
      name: 'gesture_system',
      builder: (context, state) => const GestureSystemView(),
    ),
    GoRoute(
      path: '/legacy-crafting',
      name: 'legacy_crafting',
      builder: (context, state) => const LegacyCraftingScreen(),
    ),
    GoRoute(
      path: '/mixed-3d-crafting',
      name: 'mixed_3d_crafting',
      builder: (context, state) => const Mixed3dCraftingView(),
    ),
    GoRoute(
      path: '/cards-debug',
      name: 'cards_debug',
      builder: (context, state) => const CardsDebugView(),
    ),
    GoRoute(
      path: '/book',
      name: 'book',
      builder: (context, state) => const BookView(),
    ),
    GoRoute(
      path: '/craft-model-preview',
      name: 'craft_model_preview',
      builder: (context, state) => const CraftModelPreviewView(),
    ),
    GoRoute(
      path: '/craft-assembly',
      name: 'craft_assembly',
      builder: (context, state) => const CraftAssemblyView(),
    ),
    GoRoute(
      path: '/landscape-tiles-debug',
      name: 'landscape_tiles_debug',
      builder: (context, state) => const LandscapeTilesDebugView(),
    ),
    GoRoute(
      path: '/test3dmapview',
      name: 'test3dmapview',
      builder: (context, state) => const Test3dMapView(),
    ),
    GoRoute(
      path: '/movement-lab',
      name: 'movement_lab',
      builder: (context, state) => const MovementLabView(),
    ),
    GoRoute(
      path: '/expression-lab',
      name: 'expression_lab',
      builder: (context, state) => const ExpressionLabView(),
    ),
    GoRoute(
      path: '/papercut-puzzles',
      name: 'papercut_puzzles',
      builder: (context, state) => const PapercutPuzzlesView(),
    ),
    GoRoute(
      path: '/craft-editor',
      name: 'craft_editor',
      builder: (context, state) => const CraftEditorView(),
    ),
    GoRoute(
      path: '/dynamic-grid-puzzles',
      name: 'dynamic_grid_puzzles',
      builder: (context, state) => const DynamicGridPuzzlesView(),
    ),
    GoRoute(
      path: '/mixed-crafting',
      name: 'mixed_crafting_view',
      builder: (context, state) => const MixedCraftingView(),
    ),
    GoRoute(
      path: '/blueprint-examination',
      name: 'blueprint_examination',
      builder: (context, state) {
        final extra = state.extra;
        final blueprint = extra is GridBlueprint ? extra : null;
        return BlueprintExaminationView(blueprint: blueprint);
      },
    ),
    GoRoute(
      path: '/grid-puzzles',
      name: 'grid_puzzles',
      builder: (context, state) {
        final extra = state.extra;
        final blueprint = extra is GridBlueprint ? extra : null;
        return GridPuzzleView(
          initial: blueprint,
          returnToEditor: blueprint != null,
        );
      },
    ),
    GoRoute(
      path: '/puzzle-editor',
      name: 'puzzle_editor',
      builder: (context, state) => const PuzzleEditorView(),
    ),
    GoRoute(
      path: '/tool-animations',
      name: 'tool_animations',
      builder: (context, state) => const ToolAnimationView(),
    ),
    GoRoute(
      path: '/flatgram',
      name: 'flatgram',
      builder: (context, state) => const FlatgramView(),
    ),
    GoRoute(
      path: '/tilewalk',
      name: 'tilewalk',
      builder: (context, state) => const TilewalkView(),
    ),
    GoRoute(
      path: '/line-puzzle',
      name: 'line_puzzle',
      builder: (context, state) => const LinePuzzleView(),
    ),
    GoRoute(
      path: '/asmr',
      name: 'asmr',
      builder: (context, state) => const AsmrView(),
    ),
    GoRoute(
      path: '/asmr-split',
      name: 'asmr_split',
      builder: (context, state) => const AsmrSplitView(),
    ),
    GoRoute(
      path: '/craft-room',
      name: 'craft_room',
      builder: (context, state) => const CraftRoomView(),
    ),
  ],
);

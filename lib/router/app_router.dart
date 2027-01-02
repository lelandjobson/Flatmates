import 'package:go_router/go_router.dart';
import '../screens/room_builder_view.dart';

const kInitialLocation = '/room-builder';
final router = GoRouter(
  initialLocation: kInitialLocation,
  routes: [
    GoRoute(path: '/', redirect: (context, state) => kInitialLocation),
    GoRoute(
      path: '/room-builder',
      name: 'room_builder',
      builder: (context, state) => const RoomBuilderView(),
    ),
  ],
);

import 'package:integration_test/integration_test.dart';
import '../test/rendering/gpu/raster_test.dart' as raster;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  raster.main();
}

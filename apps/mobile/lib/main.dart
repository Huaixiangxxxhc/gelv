import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/feature_matrix.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final featureMatrix = await FeatureMatrix.load();
  runApp(GelvApp(featureMatrix: featureMatrix));
}

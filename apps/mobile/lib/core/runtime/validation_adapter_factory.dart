import '../app_config.dart';
import '../validation_adapter.dart';
import 'demo_dependencies.dart';
import 'production_dependencies.dart';

ValidationAdapter createValidationAdapter() {
  if (AppConfig.production || !AppConfig.useMock) {
    return createProductionValidationAdapter();
  }
  return createDemoValidationAdapter();
}

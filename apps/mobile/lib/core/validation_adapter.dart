import '../models/validation_report.dart';
import 'engine_examples.dart';

abstract interface class ValidationAdapter {
  bool get isMock;

  String debugLabel();

  Future<String> loadExampleText(EngineSnapshotExample example);

  Future<ValidationReport> validate({
    required String text,
    required ValidationProfile profile,
    Genre genre = Genre.auto,
    bool simulateDelay = false,
    bool simulateFailure = false,
  });

  void dispose();
}

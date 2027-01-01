import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads bundled real spectrum (806 tunes / 2241 variants) and pingshui rhyme (106 groups)', () async {
    final bundle = await BundledSpectraAdapter().loadAll();

    expect(bundle.spectrum.tunes.length, 806);
    final variantCount = bundle.spectrum.tunes.fold<int>(
      0,
      (sum, tune) => sum + tune.variants.length,
    );
    expect(variantCount, 2241);
    expect(bundle.spectrum.book.name, contains('钦定词谱'));
    expect(bundle.spectrum.tunes.any((tune) => tune.name == '忆江南'), isTrue);

    expect(bundle.rhyme.system.id, 'ping_shui_106');
    expect(bundle.rhyme.groups.length, 106);
    final charCount = bundle.rhyme.groups.fold<int>(
      0,
      (sum, g) => sum + g.chars.length,
    );
    expect(charCount, 10548);
    expect(bundle.rhyme.groups.where((g) => g.tone == '平').length, 30);
    expect(bundle.rhyme.groups.where((g) => g.tone == '入').length, 17);
    expect(bundle.rhyme.groups.any((g) => g.chars.contains('看')), isTrue);

    expect(bundle.reverseSamples.samples, isNotEmpty);
    expect(bundle.scriptMapping.ruleCount, greaterThan(50000));
    expect(bundle.scriptMapping.source.sourceId, 'opencc');
    expect(bundle.scriptMapping.source.version, 'ver.1.4.2');
    expect(bundle.scriptMapping.source.license, 'Apache-2.0');
  });

  test('caches bundle and never references mock adapters', () async {
    final adapter = BundledSpectraAdapter();
    expect(adapter.debugLabel(), 'bundled_spectra');
    final first = await adapter.loadAll();
    final second = await adapter.loadAll();
    expect(identical(first, second), isTrue);
  });
}

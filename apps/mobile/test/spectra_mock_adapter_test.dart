import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/spectra/spectra_models.dart';
import 'package:gelv_mobile/mock/spectra_mock_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'parses the real spectrum and rhyme fixtures with expected coverage',
    () async {
      final bundle = await SpectraMockAdapter().loadAll();

      expect(bundle.spectrum.book.name, '钦定词谱');
      expect(bundle.spectrum.book.sourceId, 'qinding_cipu');
      expect(bundle.spectrum.tunes, hasLength(1));
      final tune = bundle.spectrum.tunes.single;
      expect(tune.name, '忆江南');
      expect(tune.aliases, containsAll(['望江南', '江南好']));
      expect(tune.variants, hasLength(2));
      expect(tune.variants.first.isStandard, isTrue);
      expect(tune.variants.first.lineCount, 5);
      expect(tune.variants.first.charCount, 27);
      expect(tune.variants.last.isStandard, isFalse);
      expect(tune.variants.last.sections, 2);
      expect(tune.variants.last.lineCount, 10);
      expect(tune.variants.last.charCount, 54);

      final kanGroups = bundle.rhyme.groups.where(
        (group) => group.containsCharacter('看'),
      );
      expect(kanGroups.map((group) => group.name), ['上平十四寒', '去声十五翰']);
      expect(
        bundle.rhyme.groups.firstWhere((group) => group.name == '上平十四寒').tone,
        '平',
      );
    },
  );

  test(
    'reverse samples match text and sort candidates by score descending',
    () async {
      final bundle = await SpectraMockAdapter().loadAll();

      final complete = bundle.findReverseSample(
        '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？',
      );
      expect(complete, isNotNull);
      expect(complete!.result.candidates.map((item) => item.score), [1.0, 0.8]);
      expect(complete.result.candidates.last.notes.single, contains('未按满足计分'));

      final fragment = bundle.findReverseSample('江南好');
      expect(fragment, isNotNull);
      expect(fragment!.isFragment, isTrue);
      expect(fragment.result.candidates.map((item) => item.score), [
        0.544,
        0.435,
      ]);
      expect(
        fragment.result.candidates.every(
          (item) => item.rhymeConsistent == null,
        ),
        isTrue,
      );
      expect(bundle.findReverseSample('不存在的句子'), isNull);
    },
  );

  test(
    'OpenCC script mapping converts both ways with phrase disambiguation',
    () async {
      final bundle = await SpectraMockAdapter().loadAll();
      final mapping = bundle.scriptMapping;

      expect(mapping.ruleCount, greaterThan(50000));
      expect(mapping.disclaimer, contains('OpenCC'));
      expect(mapping.source.sourceId, 'opencc');
      expect(mapping.source.version, 'ver.1.4.2');
      expect(mapping.source.license, 'Apache-2.0');

      final forward = bundle.convertScript(
        '国风诗词语韵声调乐怀忆归来旧乡万门泪台却峰恒',
        ScriptDirection.simplifiedToTraditional,
      );
      expect(forward.output, '國風詩詞語韻聲調樂懷憶歸來舊鄉萬門淚臺卻峯恆');
      expect(forward.differences, hasLength(22));
      expect(forward.differences.first.rule?.note, 'OpenCC 字符映射');

      final backward = bundle.convertScript(
        '國風詩詞',
        ScriptDirection.traditionalToSimplified,
      );
      expect(backward.output, '国风诗词');
      expect(backward.differences, hasLength(4));

      final phrase = bundle.convertScript(
        '头发发展，皇后后面，软件鼠标，里面面条。',
        ScriptDirection.simplifiedToTraditional,
      );
      expect(phrase.output, '頭髮發展，皇后後面，軟件鼠標，裏面麪條。');
      expect(
        phrase.differences.any(
          (item) => item.original == '头发' && item.converted == '頭髮',
        ),
        isTrue,
      );
      expect(phrase.differences.any((item) => item.original == '皇后'), isFalse);
      final reversePhrase = bundle.convertScript(
        '頭髮發展，皇后後面，軟件鼠標',
        ScriptDirection.traditionalToSimplified,
      );
      expect(reversePhrase.output, '头发发展，皇后后面，软件鼠标');
    },
  );

  test('adapter can simulate a load failure', () async {
    await expectLater(
      SpectraMockAdapter(simulateFailure: true).loadAll(),
      throwsA(isA<SpectraMockException>()),
    );
  });
}

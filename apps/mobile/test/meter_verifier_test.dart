import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/features/assistant/rag/meter_verifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'detects proofreading intent and defaults plain poems to verification',
    () {
      expect(MeterIntent.isVerificationRequest('请帮我校对下面这首词的格律'), isTrue);
      expect(
        MeterIntent.isVerificationRequest('江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？'),
        isTrue,
      );
      expect(
        MeterIntent.isVerificationRequest('请介绍《忆江南》正体的句数、字数、句式与韵脚'),
        isFalse,
      );
      expect(MeterIntent.isVerificationRequest('江南好，风景旧曾谙。作者是谁？'), isFalse);
      expect(MeterIntent.isVerificationRequest('《忆江南》正体有多少句、多少字？'), isFalse);
      expect(MeterIntent.isVerificationRequest('平水韵中“看”字属于哪些韵部？'), isFalse);
    },
  );

  test('matches 忆江南 and builds per-line pattern/text comparison', () async {
    final bundle = await BundledSpectraAdapter().loadAll();
    final result = MeterVerifier(bundle)
        .verify('江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？');

    expect(result.genre, 'ci');
    expect(result.title, contains('忆江南'));
    expect(result.title, contains('正体'));
    expect(result.confidence, greaterThan(0.7));
    expect(result.lines, hasLength(5));
    expect(result.lines.first.pattern, '平中仄');
    expect(result.lines.first.text, '江南好');
    expect(result.lines.last.text, '能不忆江南');
    expect(result.rhymeChars, isNotEmpty);
    expect(result.toJson()['lines'], hasLength(5));
  });

  test('matches regulated verse and keeps colored pattern slots', () async {
    final bundle = await BundledSpectraAdapter().loadAll();
    final result = MeterVerifier(bundle).verify('白日依山尽，黄河入海流。欲穷千里目，更上一层楼。');

    expect(result.genre, 'shi');
    expect(result.title, contains('五言绝句'));
    expect(result.confidence, greaterThan(0.7));
    expect(result.lines, hasLength(4));
    expect(result.lines.first.text, '白日依山尽');
    expect(result.lines.first.pattern.length, 5);
  });

  test(
    'skips poem title, tune name and author prefix before proofreading',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();

      final shi = MeterVerifier(bundle)
          .verify('登鹳雀楼\n作者：王之涣\n白日依山尽，黄河入海流。欲穷千里目，更上一层楼。');
      expect(shi.genre, 'shi');
      expect(shi.title, contains('五言绝句'));
      expect(shi.lines, hasLength(4));
      expect(shi.lines.first.text, '白日依山尽');

      final ci = MeterVerifier(bundle)
          .verify('词牌：忆江南\n作者：白居易\n江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？');
      expect(ci.genre, 'ci');
      expect(ci.title, contains('忆江南'));
      expect(ci.lines, hasLength(5));
      expect(ci.lines.first.text, '江南好');
    },
  );

  test(
    'falls back to actual tones when no tune or regulated form matches',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final result = MeterVerifier(bundle).verify('这是一段无法匹配词谱的测试文本');

      expect(result.genre, 'unknown');
      expect(result.confidence, 0);
      expect(result.lines, isNotEmpty);
      expect(result.issues, isNotEmpty);
    },
  );

  test(
    'labels rhyme group at rhyme feet and lists polyphone readings',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();
      final result = MeterVerifier(bundle).verify('孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。');

      expect(result.lines[0].rhyme, '上平十四寒');
      expect(result.lines[1].rhyme, '上平十四寒');
      expect(result.lines[2].rhyme, isNull);
      expect(result.lines[3].rhyme, '上平十四寒 / 去声十五翰');
      final notes = result.polyphoneNotes.join('\n');
      expect(notes, contains('韵脚“看”（第 4 句第 5 字）是多音字，请自行核查'));
      expect(notes, contains('平声（上平十四寒）'));
      expect(notes, contains('仄声（去声十五翰）'));
      expect((result.toJson()['lines'] as List).last['rhyme'], '上平十四寒 / 去声十五翰');
      expect(result.toJson()['polyphone_notes'], isNotEmpty);
    },
  );

  test('warns for tone-shifting polyphone inside a line without listing all rhymes', () async {
    final bundle = await BundledSpectraAdapter().loadAll();
    final result = MeterVerifier(bundle).verify('看山临水坐，听雨入林眠。客路归何处，孤村起暮烟。');

    final notes = result.polyphoneNotes.join('\n');
    expect(notes, contains('第 1 句第 1 字“看”是多音字，请自行核查'));
    expect(result.lines.first.rhyme, isNull);
  });
}

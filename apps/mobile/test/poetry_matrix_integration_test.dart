import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/app_config.dart';
import 'package:gelv_mobile/core/ffi/ffi_validation_adapter.dart';
import 'package:gelv_mobile/data/bundled_spectra_adapter.dart';
import 'package:gelv_mobile/features/assistant/assistant_models.dart';
import 'package:gelv_mobile/features/assistant/rag/meter_verifier.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_assistant_adapter.dart';
import 'package:gelv_mobile/features/assistant/rag/rag_corpus.dart';
import 'package:gelv_mobile/features/settings/api_key_store.dart';
import 'package:gelv_mobile/features/spectra/spectra_models.dart';
import 'package:gelv_mobile/models/validation_report.dart';
import 'package:gelv_secure_store/gelv_secure_store.dart';

String _resolveDllPath() {
  final configured = AppConfig.ffiLibPath.trim();
  if (configured.isNotEmpty) {
    return configured;
  }
  return '${Directory.current.path}${Platform.pathSeparator}'
      'dist${Platform.pathSeparator}ffi${Platform.pathSeparator}'
      'windows-x64${Platform.pathSeparator}metre_ffi.dll';
}

// 在线来源：michaelliao/shici.puppylab.org（main 分支，Apache-2.0）。
// 作品正文按仓库 web/src/main/resources/text/ 下的文本文件读取。
const _dengGuanQueLou = '白日依山尽，黄河入海流。欲穷千里目，更上一层楼。'; // 王之涣《登鹳雀楼》五绝
const _zaoFaBaiDiCheng = '朝辞白帝彩云间，千里江陵一日还。两岸猿声啼不住，轻舟已过万重山。'; // 李白《早发白帝城》七绝
const _chunWang =
    '国破山河在，城春草木深。感时花溅泪，恨别鸟惊心。'
    '烽火连三月，家书抵万金。白头搔更短，浑欲不胜簪。'; // 杜甫《春望》五律
const _dengGao =
    '风急天高猿啸哀，渚清沙白鸟飞回。无边落木萧萧下，不尽长江滚滚来。'
    '万里悲秋常作客，百年多病独登台。艰难苦恨繁霜鬓，潦倒新停浊酒杯。'; // 杜甫《登高》七律
const _shengChaZi =
    '去年元夜时，花市灯如昼。月上柳梢头，人约黄昏后。'
    '今年元夜时，月与灯依旧。不见去年人，泪湿春衫袖。'; // 欧阳修《生查子·元夕》
const _dieLianHua =
    '花褪残红青杏小。燕子飞时，绿水人家绕。枝上柳绵吹又少，天涯何处无芳草。'
    '墙里秋千墙外道。墙外行人，墙里佳人笑。笑渐不闻声渐悄，多情却被无情恼。'; // 苏轼《蝶恋花·春景》
const _ruMengLing =
    '常记溪亭日暮，沉醉不知归路。兴尽晚回舟，误入藕花深处。'
    '争渡，争渡，惊起一滩鸥鹭。'; // 李清照《如梦令·常记溪亭日暮》
const _huanXiSha =
    '灯尽垂花月似霜。薄帘映月两交光。酒醺红粉自生香。'
    '双手舞馀拖翠袖，一声歌已釂金觞。休回娇眼断人肠。'; // 欧阳修《浣溪沙》

// 自编测试作品。
const _generatedPassJueju = '夜静山风起，清溪映月明。闲歌秋色里，独坐对泉声。';
const _generatedFailJueju = '春风入小楼，夜雨打红舟。举目望明月，夜雨连江清。';
const _generatedPendingJueju = '孤灯照夜寒，客路久盘桓。欲问归期事，凭栏独自看。';
const _generatedCiWrongRhyme = '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江东？';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final skipReason = Platform.isWindows
      ? false
      : '真实 metre_ffi 动态库仅在 Windows 本机验证';

  test(
    'fetched online shi works validate across five/seven and jueju/lvshi',
    () async {
      final adapter = FfiValidationAdapter(
        libraryPathOverride: _resolveDllPath(),
      );
      addTearDown(adapter.dispose);

      final wujue = await adapter.validate(
        text: _dengGuanQueLou,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(wujue.status, ValidationStatus.pass);
      expect(wujue.recognized?.genre, Genre.shi);
      expect(wujue.recognized?.form, '五言绝句');
      expect(wujue.lines, hasLength(4));

      final qijue = await adapter.validate(
        text: _zaoFaBaiDiCheng,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(qijue.status, ValidationStatus.pass);
      expect(qijue.recognized?.form, '七言绝句');

      final wulv = await adapter.validate(
        text: _chunWang,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(wulv.status, ValidationStatus.pass);
      expect(wulv.recognized?.form, '五言律诗');

      final qilvStrict = await adapter.validate(
        text: _dengGao,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(qilvStrict.recognized?.genre, Genre.shi);
      expect(qilvStrict.recognized?.form, '七言律诗');
      expect(qilvStrict.status, ValidationStatus.fail);
      expect(
        qilvStrict.issues.where((issue) => issue.ruleId == 'shi.fixed_tone'),
        hasLength(1),
      );
      expect(
        qilvStrict.issues.any((issue) => issue.ruleId == 'shi.unknown_char'),
        isFalse,
      );

      final qilvLoose = await adapter.validate(
        text: _dengGao,
        profile: ValidationProfile.loose,
        genre: Genre.shi,
      );
      expect(qilvLoose.recognized?.form, '七言律诗');
      expect(
        qilvLoose.recognized?.variantId,
        contains('shi.qiyan.lvshi.zeqi_ruyun'),
      );
    },
    skip: skipReason,
  );

  test('fetched Song ci works validate and same-shape ci can be selected separately', () async {
    final adapter = FfiValidationAdapter(
      libraryPathOverride: _resolveDllPath(),
    );
    addTearDown(adapter.dispose);

    final ciPoems = <(String, String, String)>[
      ('生查子·元夕', _shengChaZi, '生查子'),
      ('蝶恋花·春景', _dieLianHua, '蝶恋花'),
      ('如梦令', _ruMengLing, '如梦令'),
      ('浣溪沙', _huanXiSha, '浣溪沙'),
    ];
    for (final (title, text, tune) in ciPoems) {
      final report = await adapter.validate(
        text: text,
        profile: ValidationProfile.strict,
        genre: Genre.ci,
      );
      expect(report.status, ValidationStatus.pass, reason: title);
      expect(report.recognized?.genre, Genre.ci, reason: title);
      expect(report.recognized?.form, contains(tune), reason: title);
    }

    final asCi = await adapter.validate(
      text: _shengChaZi,
      profile: ValidationProfile.strict,
      genre: Genre.ci,
    );
    final asShi = await adapter.validate(
      text: _shengChaZi,
      profile: ValidationProfile.strict,
      genre: Genre.shi,
    );
    expect(asCi.recognized?.genre, Genre.ci);
    expect(asCi.recognized?.form, contains('生查子'));
    expect(asShi.recognized?.genre, Genre.shi);
    expect(asShi.recognized?.form, '五言律诗');
  }, skip: skipReason);

  test(
    'self-generated works cover pass fail pending and ci error paths',
    () async {
      final adapter = FfiValidationAdapter(
        libraryPathOverride: _resolveDllPath(),
      );
      addTearDown(adapter.dispose);

      final pass = await adapter.validate(
        text: _generatedPassJueju,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(pass.status, ValidationStatus.pass);
      expect(pass.recognized?.form, '五言绝句');

      final fail = await adapter.validate(
        text: _generatedFailJueju,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(fail.status, ValidationStatus.fail);
      expect(
        fail.issues.any((issue) => issue.ruleId == 'shi.fixed_tone'),
        isTrue,
      );

      final pending = await adapter.validate(
        text: _generatedPendingJueju,
        profile: ValidationProfile.strict,
        genre: Genre.shi,
      );
      expect(pending.status, ValidationStatus.pending);
      expect(
        pending.issues.any((issue) => issue.ruleId == 'shi.duoyin'),
        isTrue,
      );
      expect(pending.readingPaths.length, greaterThanOrEqualTo(2));

      final ciError = await adapter.validate(
        text: _generatedCiWrongRhyme,
        profile: ValidationProfile.strict,
        genre: Genre.ci,
      );
      expect(ciError.status, ValidationStatus.fail);
      expect(ciError.recognized?.genre, Genre.ci);
      expect(ciError.recognized?.form, contains('忆江南'));
      expect(ciError.issues.any((issue) => issue.ruleId == 'ci.rhyme'), isTrue);
    },
    skip: skipReason,
  );

  test('strips leading title tune and author before FFI validation', () async {
    final adapter = FfiValidationAdapter(
      libraryPathOverride: _resolveDllPath(),
    );
    addTearDown(adapter.dispose);

    final shi = await adapter.validate(
      text: '登鹳雀楼\n作者：王之涣\n$_dengGuanQueLou',
      profile: ValidationProfile.strict,
      genre: Genre.shi,
    );
    expect(shi.status, ValidationStatus.pass);
    expect(shi.recognized?.form, '五言绝句');
    expect(shi.lines, hasLength(4));
    expect(shi.input.text, isNot(contains('登鹳雀楼')));
    expect(shi.input.text, isNot(contains('王之涣')));

    final ci = await adapter.validate(
      text: '词牌：忆江南\n作者：白居易\n江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？',
      profile: ValidationProfile.strict,
      genre: Genre.ci,
    );
    expect(ci.status, ValidationStatus.pass);
    expect(ci.recognized?.genre, Genre.ci);
    expect(ci.recognized?.form, contains('忆江南'));
    expect(ci.lines, hasLength(5));
    expect(ci.input.text, isNot(startsWith('词牌')));
  }, skip: skipReason);

  test(
    'bundled spectra rhyme OpenCC RAG semantic search and proofreading work',
    () async {
      final bundle = await BundledSpectraAdapter().loadAll();

      expect(bundle.spectrum.tunes, hasLength(806));
      expect(
        bundle.spectrum.tunes.fold<int>(
          0,
          (sum, tune) => sum + tune.variants.length,
        ),
        2241,
      );
      expect(bundle.rhyme.groups, hasLength(106));
      expect(
        bundle.rhyme.groups.where((group) => group.containsCharacter('看')),
        hasLength(2),
      );
      expect(bundle.scriptMapping.source.sourceId, 'opencc');
      expect(bundle.scriptMapping.ruleCount, greaterThan(50000));
      final converted = bundle.convertScript(
        '头发发展，皇后后面，软件鼠标',
        ScriptDirection.simplifiedToTraditional,
      );
      expect(converted.output, '頭髮發展，皇后後面，軟件鼠標');
      expect(
        converted.differences.any(
          (item) => item.original == '皇后' && item.converted == '皇后',
        ),
        isFalse,
      );

      final corpus = RagCorpus.fromSources(spectra: bundle);
      expect(corpus.documents, hasLength(2347));
      final semanticHits = corpus.search('银河系黑洞质量');
      expect(semanticHits, isNotEmpty);
      expect(semanticHits.first.semanticScore, greaterThan(0));
      final kanHits = corpus.search('平水韵 看', limit: 20);
      expect(
        kanHits.any(
          (hit) =>
              hit.document.kind == 'rhyme' && hit.document.text.contains('看'),
        ),
        isTrue,
      );

      expect(MeterIntent.isVerificationRequest(_generatedPassJueju), isTrue);
      expect(MeterIntent.isVerificationRequest('请介绍杜甫《登高》的作者和典故'), isFalse);
      final verification = MeterVerifier(bundle).verify(_generatedPassJueju);
      expect(verification.genre, 'shi');
      expect(verification.lines, hasLength(4));
      expect(
        verification.lines.every(
          (line) =>
              line.pattern.isNotEmpty &&
              line.pattern.runes.every(
                (rune) =>
                    const {'平', '中', '仄'}.contains(String.fromCharCode(rune)),
              ),
        ),
        isTrue,
      );

      final assistant = RagAssistantAdapter(
        keyStore: ApiKeyStore(InMemorySecureStore()),
        spectraOverride: bundle,
        corpusOverride: corpus,
        llmClientFactory: (_) => throw StateError('本地校对不应调用模型'),
      );
      final result = await assistant.ask(question: _generatedPassJueju);
      expect(result.response.status, isNot(AssistantStatus.refused));
      final rag =
          result.response.structuredData!['rag'] as Map<String, dynamic>;
      final structured = rag['verification'] as Map<String, dynamic>;
      expect(structured['lines'], hasLength(4));
      expect(rag['thinking_steps'], isNotEmpty);
      expect(result.response.evidence.length, inInclusiveRange(1, 5));
    },
  );
}

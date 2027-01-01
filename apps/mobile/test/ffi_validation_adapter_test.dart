import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/core/app_config.dart';
import 'package:gelv_mobile/core/engine_examples.dart';
import 'package:gelv_mobile/core/ffi/ffi_validation_adapter.dart';
import 'package:gelv_mobile/models/validation_report.dart';

String _resolveDllPath() {
  final configured = AppConfig.ffiLibPath.trim();
  if (configured.isNotEmpty) {
    return configured;
  }
  return '${Directory.current.path}${Platform.pathSeparator}'
      'dist${Platform.pathSeparator}ffi${Platform.pathSeparator}'
      'windows-x64${Platform.pathSeparator}metre_ffi.dll';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final isWindows = Platform.isWindows;
  final skipReason = isWindows ? false : 'Windows FFI 动态库仅在 Windows 上验证';

  test(
    'validates pass and pending reports through the real metre_ffi DLL',
    () async {
      final adapter = FfiValidationAdapter(
        libraryPathOverride: _resolveDllPath(),
      );
      addTearDown(adapter.dispose);

      final pass = await adapter.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.strict,
      );
      expect(pass.status, ValidationStatus.pass);
      expect(pass.recognized?.form, '五言绝句');
      expect(pass.datasetVersion.id, 'poetry-core');

      final pending = await adapter.validate(
        text: EngineSnapshotExample.pendingDuoyin.sampleText,
        profile: ValidationProfile.strict,
      );
      expect(pending.status, ValidationStatus.pending);
      final kan = pending.lines
          .expand((line) => line.chars)
          .firstWhere((char) => char.char == '看');
      expect(kan.tone, Tone.unknown);
      expect(kan.candidates, isNotEmpty);

      final counts = adapter.debugCallCounts;
      expect(counts['metre_ffi_abi_version'], 1);
      expect(counts['metre_pack_create'], 1);
      expect(counts['metre_validate'], 2);
      expect(counts['metre_string_free'], 2);
      // 卸载 adapter 时会释放 pack 句柄。
      adapter.dispose();
      expect(adapter.debugCallCounts['metre_pack_destroy'], 1);
    },
    skip: skipReason,
  );

  test(
    'reports readable FFI errors and uses last_error on bad datapack',
    () async {
      final adapter = FfiValidationAdapter(
        libraryPathOverride: _resolveDllPath(),
      );
      addTearDown(adapter.dispose);
      await adapter.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.strict,
      );

      await expectLater(
        adapter.validate(text: '   ', profile: ValidationProfile.strict),
        throwsA(
          isA<FfiValidationException>()
              .having((error) => error.code, 'code', 'MISSING_FIELD')
              .having((error) => error.message, 'message', contains('不能为空')),
        ),
      );

      final badDatapack = FfiValidationAdapter(
        libraryPathOverride: _resolveDllPath(),
        datapackJsonOverride: '{not valid json',
      );
      addTearDown(badDatapack.dispose);
      await expectLater(
        badDatapack.validate(
          text: EngineSnapshotExample.passJueju.sampleText,
          profile: ValidationProfile.strict,
        ),
        throwsA(
          isA<FfiValidationException>().having(
            (error) => error.code,
            'code',
            'INVALID_DATAPACK',
          ),
        ),
      );
      final counts = badDatapack.debugCallCounts;
      expect(counts['metre_ffi_abi_version'], 1);
      expect(counts['metre_pack_create'], 1);
      expect(counts['metre_ffi_last_error'], 1);
      expect(counts['metre_validate'], isNull);
      expect(counts['metre_string_free'], isNull);
    },
    skip: skipReason,
  );

  test('recognizes and validates ci through the real metre_ffi DLL with bundled spectrum', () async {
    const yijiangnan = '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江南？';
    final adapter = FfiValidationAdapter(
      libraryPathOverride: _resolveDllPath(),
    );
    addTearDown(adapter.dispose);

    final zheng = await adapter.validate(
      text: yijiangnan,
      profile: ValidationProfile.strict,
    );
    expect(
      zheng.status,
      ValidationStatus.pass,
      reason: zheng.issues.map((issue) => issue.message).join('；'),
    );
    expect(zheng.recognized?.genre, Genre.ci);
    expect(zheng.recognized?.form, contains('忆江南'));
    expect(zheng.recognized?.variantId, 'ci.real.fea6e3fae4ef');
    expect(zheng.lines.length, 5);
    // “不”应取入声（仄），末句平仄为“平仄仄平平”。
    expect(zheng.lines[4].tones.map((tone) => tone.wireValue).join(), '平仄仄平平');

    // 欧阳修《望江南·忆江南》双调（54 字），对应真实谱库中的 10 句变格。
    const shuangdiao =
        '江南蝶，斜日一双双。身似何郎全傅粉，心如韩寿爱偷香。天赋与轻狂。'
        '微雨后，薄翅腻烟光。才伴游蜂来小院，又随飞絮过东墙。长是为花忙。';
    final doubled = await adapter.validate(
      text: shuangdiao,
      profile: ValidationProfile.strict,
    );
    expect(
      doubled.status,
      ValidationStatus.pass,
      reason: doubled.issues.map((issue) => issue.message).join('；'),
    );
    expect(doubled.recognized?.genre, Genre.ci);
    expect(doubled.recognized?.form, contains('忆江南'));
    expect(doubled.recognized?.variantId, 'ci.real.f372560031c1');
    expect(doubled.lines.length, 10);

    final mismatch = await adapter.validate(
      text: '江南好，风景旧曾谙。日出江花红胜火，春来江水绿如蓝。能不忆江东？',
      profile: ValidationProfile.strict,
    );
    expect(mismatch.status, ValidationStatus.fail);
    expect(mismatch.recognized?.genre, Genre.ci);
    expect(mismatch.issues.any((issue) => issue.ruleId == 'ci.rhyme'), isTrue);

    // 同形文本必须由用户选择的文体分开判断：8 句 × 5 字既是五言律诗
    // 结构，也可命中《生查子》等词牌；显式选择诗/词应分别返回对应文体。
    const shengchazi =
        '去年元夜时，花市灯如昼。月上柳梢头，人约黄昏后。'
        '今年元夜时，月与灯依旧。不见去年人，泪湿春衫袖。';
    final asCi = await adapter.validate(
      text: shengchazi,
      profile: ValidationProfile.strict,
      genre: Genre.ci,
    );
    expect(asCi.recognized?.genre, Genre.ci);
    expect(asCi.recognized?.form, contains('生查子'));
    final asShi = await adapter.validate(
      text: shengchazi,
      profile: ValidationProfile.strict,
      genre: Genre.shi,
    );
    expect(asShi.recognized?.genre, Genre.shi);
    expect(asShi.recognized?.form, contains('五言律诗'));
  }, skip: skipReason);

  test('fails closed when the dynamic library is missing or corrupt', () async {
    final missing = FfiValidationAdapter(
      libraryPathOverride:
          '${Directory.current.path}'
          '${Platform.pathSeparator}dist${Platform.pathSeparator}'
          'ffi${Platform.pathSeparator}missing${Platform.pathSeparator}'
          'metre_ffi.dll',
    );
    addTearDown(missing.dispose);
    await expectLater(
      missing.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.strict,
      ),
      throwsA(
        isA<FfiValidationException>().having(
          (error) => error.code,
          'code',
          'LIBRARY_NOT_FOUND',
        ),
      ),
    );

    final corruptPath = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'gelv_corrupt_${DateTime.now().microsecondsSinceEpoch}.dll',
    );
    await corruptPath.writeAsBytes([0, 1, 2, 3, 4, 5]);
    addTearDown(() async {
      if (await corruptPath.exists()) {
        await corruptPath.delete();
      }
    });
    final corrupt = FfiValidationAdapter(libraryPathOverride: corruptPath.path);
    addTearDown(corrupt.dispose);
    await expectLater(
      corrupt.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.strict,
      ),
      throwsA(
        isA<FfiValidationException>().having(
          (error) => error.code,
          'code',
          'LIBRARY_NOT_FOUND',
        ),
      ),
    );
  }, skip: skipReason);

  test(
    'uses GELV_FFI_LIB through the default constructor path',
    () async {
      final adapter = FfiValidationAdapter();
      addTearDown(adapter.dispose);
      final report = await adapter.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.loose,
      );
      expect(report.profile, ValidationProfile.loose);
      expect(report.input.profile, ValidationProfile.loose);
    },
    skip: !isWindows
        ? skipReason
        : AppConfig.ffiLibPath.trim().isEmpty
        ? '仅在通过 --dart-define=GELV_FFI_LIB=... 运行时执行'
        : false,
  );

  test('bare soname is passed to DynamicLibrary.open instead of becoming a file path', () async {
    // 回归：Android 构建曾传 GELV_FFI_LIB=libmetre_ffi.so，被错误转成
    // File(...).absolute 后按路径打开导致 LIBRARY_NOT_FOUND。soname 必须原样交给链接器。
    final adapter = FfiValidationAdapter(
      libraryPathOverride: 'libmetre_ffi.so',
    );
    addTearDown(adapter.dispose);
    await expectLater(
      adapter.validate(
        text: EngineSnapshotExample.passJueju.sampleText,
        profile: ValidationProfile.strict,
      ),
      throwsA(
        isA<FfiValidationException>()
            .having((e) => e.code, 'code', 'LIBRARY_NOT_FOUND')
            .having(
              (e) => e.message,
              'message',
              contains('无法加载 metre_ffi 动态库：libmetre_ffi.so'),
            ),
      ),
    );
  });
}

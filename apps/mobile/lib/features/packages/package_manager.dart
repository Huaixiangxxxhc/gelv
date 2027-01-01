import 'dart:convert';

import 'package:flutter/services.dart';

import 'package_models.dart';

class PackageManagerException implements Exception {
  const PackageManagerException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OfflineModeException extends PackageManagerException {
  const OfflineModeException() : super('当前离线，数据包下载与更新已禁用；本地校验、谱韵和资料查询仍可用。');
}

class PackageChecksumException extends PackageManagerException {
  const PackageChecksumException() : super('校验和不匹配，已拒绝安装并保留旧版本。');
}

class PackageManager {
  PackageManager({
    AssetBundle? assetBundle,
    this.operationDelay = Duration.zero,
    this.simulateLoadFailure = false,
  }) : _assetBundle = assetBundle ?? rootBundle;

  static const String catalogAsset = 'assets/mock/packages/packages.json';

  final AssetBundle _assetBundle;
  final Duration operationDelay;
  final bool simulateLoadFailure;

  PackageCatalog? _catalog;
  final Map<String, String> _currentVersions = {};
  final Map<String, String> _previousVersions = {};
  final List<PackageHistoryEvent> _history = [];
  bool _offline = false;
  bool _stateInitialized = false;

  bool get isOffline => _offline;

  PackageCatalog get catalog {
    final value = _catalog;
    if (value == null) {
      throw const PackageManagerException('数据包目录尚未加载。');
    }
    return value;
  }

  List<PackageHistoryEvent> get history => List.unmodifiable(_history.reversed);

  Future<PackageCatalog> load() async {
    final cached = _catalog;
    if (cached != null) {
      return cached;
    }
    if (simulateLoadFailure) {
      throw const PackageManagerException('模拟数据包目录加载失败，请稍后重试。');
    }
    final raw = await _assetBundle.loadString(catalogAsset);
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const PackageManagerException('数据包目录顶层必须是 JSON 对象。');
    }
    final catalog = PackageCatalog.fromJson(decoded);
    _catalog = catalog;
    if (!_stateInitialized) {
      for (final package in catalog.packages) {
        if (package.initialVersion != null) {
          _currentVersions[package.id] = package.initialVersion!;
        }
      }
      _stateInitialized = true;
    }
    return catalog;
  }

  void setOffline(bool value) {
    _offline = value;
  }

  List<PackageView> get views {
    return [for (final package in catalog.packages) _viewFor(package)];
  }

  PackageView viewOf(String packageId) {
    return _viewFor(_packageById(packageId));
  }

  List<PackageHistoryEvent> historyFor(String packageId) {
    return _history
        .where((event) => event.packageId == packageId)
        .toList(growable: false)
        .reversed
        .toList(growable: false);
  }

  Future<void> install(String packageId) async {
    await _ensureLoaded();
    _ensureOnline();
    final package = _packageById(packageId);
    if (_currentVersions.containsKey(packageId)) {
      return;
    }
    await _delay();
    final target = package.latestVersion;
    _verifyChecksum(package, target, 'install');
    _currentVersions[packageId] = target.version;
    _previousVersions.remove(packageId);
    _record(
      packageId: packageId,
      action: 'install',
      toVersion: target.version,
      message: '已安装 ${package.name} ${target.version}',
    );
  }

  Future<void> update(String packageId) async {
    await _ensureLoaded();
    _ensureOnline();
    final package = _packageById(packageId);
    final current = _currentVersions[packageId];
    if (current == null) {
      throw const PackageManagerException('尚未安装该扩展包，不能执行更新。');
    }
    final target = package.latestVersion;
    if (current == target.version) {
      return;
    }
    await _delay();
    _verifyChecksum(package, target, 'update');
    _previousVersions[packageId] = current;
    _currentVersions[packageId] = target.version;
    _record(
      packageId: packageId,
      action: 'update',
      fromVersion: current,
      toVersion: target.version,
      message: '已从 $current 更新到 ${target.version}，旧版本已保留用于回滚',
    );
  }

  Future<void> rollback(String packageId) async {
    await _ensureLoaded();
    _ensureOnline();
    final package = _packageById(packageId);
    final current = _currentVersions[packageId];
    final previous = _previousVersions[packageId];
    if (current == null || previous == null) {
      throw const PackageManagerException('没有可回滚的上一版本。');
    }
    await _delay();
    _currentVersions[packageId] = previous;
    _previousVersions[packageId] = current;
    _record(
      packageId: packageId,
      action: 'rollback',
      fromVersion: current,
      toVersion: previous,
      message: '已回滚 ${package.name}：$current → $previous',
    );
  }

  Future<void> delete(String packageId) async {
    await _ensureLoaded();
    _ensureOnline();
    final package = _packageById(packageId);
    if (package.isBase) {
      throw const PackageManagerException('基础包不可删除。');
    }
    if (!_currentVersions.containsKey(packageId)) {
      return;
    }
    await _delay();
    final removed = _currentVersions.remove(packageId);
    _previousVersions.remove(packageId);
    _record(
      packageId: packageId,
      action: 'delete',
      fromVersion: removed,
      message: '已删除扩展包 ${package.name}，用户作品不受影响',
    );
  }

  PackageView _viewFor(DataPackageInfo package) {
    final current = package.findVersion(_currentVersions[package.id]);
    final previous = package.findVersion(_previousVersions[package.id]);
    final state = current == null
        ? PackageState.notInstalled
        : (current.version != package.latestVersion.version
              ? PackageState.updateAvailable
              : PackageState.installed);
    return PackageView(
      info: package,
      currentVersion: current,
      previousVersion: previous,
      state: state,
    );
  }

  DataPackageInfo _packageById(String id) {
    for (final package in catalog.packages) {
      if (package.id == id) {
        return package;
      }
    }
    throw PackageManagerException('未找到数据包：$id');
  }

  Future<void> _ensureLoaded() async {
    if (_catalog == null) {
      await load();
    }
  }

  void _ensureOnline() {
    if (_offline) {
      throw const OfflineModeException();
    }
  }

  Future<void> _delay() async {
    if (operationDelay > Duration.zero) {
      await Future<void>.delayed(operationDelay);
    }
  }

  void _verifyChecksum(
    DataPackageInfo package,
    DataPackageVersion target,
    String action,
  ) {
    if (!target.checksumMatches) {
      _record(
        packageId: package.id,
        action: '$action-failed',
        fromVersion: _currentVersions[package.id],
        toVersion: target.version,
        message: '校验和不匹配：拒绝 ${package.name} ${target.version}，旧版本保持不变',
      );
      throw const PackageChecksumException();
    }
  }

  void _record({
    required String packageId,
    required String action,
    required String message,
    String? fromVersion,
    String? toVersion,
  }) {
    _history.add(
      PackageHistoryEvent(
        packageId: packageId,
        action: action,
        timestamp: DateTime.now().toUtc().toIso8601String(),
        message: message,
        fromVersion: fromVersion,
        toVersion: toVersion,
      ),
    );
  }
}

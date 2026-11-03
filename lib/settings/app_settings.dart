import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../models/models.dart';
import 'secure_store.dart';

enum Appearance { system, light, dark }

enum AddrSlot { lan, wan }

extension AddrSlotX on AddrSlot {
  String get label => this == AddrSlot.lan ? tr('内网') : tr('外网');
}

/// 服务器档案：内网/外网双地址 + 独立 ApiKey。
class Profile {
  String name;
  String lanUrl;
  String wanUrl;
  String apiKey;

  Profile({
    this.name = '',
    this.lanUrl = '',
    this.wanUrl = '',
    this.apiKey = '',
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'lanUrl': lanUrl,
        'wanUrl': wanUrl,
        // apiKey 不进 SharedPreferences（明文 plist），单独存 SecureStore
      };

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        name: (j['name'] ?? '').toString(),
        lanUrl: (j['lanUrl'] ?? '').toString(),
        wanUrl: (j['wanUrl'] ?? '').toString(),
        apiKey: (j['apiKey'] ?? '').toString(),
      );

  Profile copy() => Profile(
        name: name,
        lanUrl: lanUrl,
        wanUrl: wanUrl,
        apiKey: apiKey,
      );

  /// 旧版单地址键迁移：把 base_url 当作内网地址。
  static Profile fromFlat(String baseUrl, String apiKey) => Profile(
        name: 'Stash',
        lanUrl: baseUrl,
        wanUrl: '',
        apiKey: apiKey,
      );
}

/// 全局设置：多档案 + 双槽选路 + 外观三模式。
/// 存储异常时降级为内存态（storageAvailable=false），不阻塞启动。
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const _kProfiles = 'profiles_v1';
  static const _kCurrent = 'current_profile';
  static const _kBaseUrl = 'base_url';
  static const _kApiKey = 'api_key';
  static const _kAppearance = 'appearance';
  static const _kSlot = 'active_slot';
  static const _kManualLock = 'manual_lock';
  static const _kReason = 'switch_reason';
  static const _kSafeMode = 'safe_mode';
  static const _kBiometricLock = 'biometric_lock';
  static const _kLanguage = 'language';

  List<Profile> profiles = [];
  String currentProfileName = '';
  Appearance appearance = Appearance.system;

  AddrSlot activeSlot = AddrSlot.lan;
  bool manualLock = false;
  String lastSwitchReason = '';
  int lastLatencyMs = -1;
  int lanLatencyMs = -1;
  int wanLatencyMs = -1;

  /// 安全模式（Stash NSFW Toggle）：开启后缩略图打码，长按临时查看。
  bool _safeMode = false;
  bool get safeMode => _safeMode;

  /// 面容解锁（Face ID / Touch ID）：开启后启动与回前台需生物识别验证。
  bool _biometricLock = false;
  bool get biometricLock => _biometricLock;

  /// 本次会话是否已完成生物识别验证（内存态，重启后重置）。
  bool _unlockedThisSession = false;
  bool get unlockedThisSession => _unlockedThisSession;

  bool storageAvailable = true;
  bool _loaded = false;
  bool _probing = false;

  bool get loaded => _loaded;
  bool get isProbing => _probing;

  Profile? get currentProfile {
    for (final p in profiles) {
      if (p.name == currentProfileName) return p;
    }
    return profiles.isEmpty ? null : profiles.first;
  }

  bool get hasProfile {
    final p = currentProfile;
    if (p == null) return false;
    // API Key 可空（对齐 iOS：Stash 未开启认证时无需 Key）
    return normalizeBase(p.lanUrl).isNotEmpty || normalizeBase(p.wanUrl).isNotEmpty;
  }

  // ---------- 基址 ----------

  String slotUrl(AddrSlot slot) {
    final p = currentProfile;
    if (p == null) return '';
    final raw = slot == AddrSlot.lan ? p.lanUrl : p.wanUrl;
    return normalizeBase(raw);
  }

  String get lanUrl => slotUrl(AddrSlot.lan);
  String get wanUrl => slotUrl(AddrSlot.wan);

  /// 生效基址（只读）：当前槽位优先，该侧未配置时直接返回另一侧。
  ///
  /// 这里不再改写 [activeSlot] / [manualLock]——取地址是高频只读操作（每个
  /// buildApi()、每张图都会调），读时纠正会让设置页显示与实际生效状态错位，
  /// 且不落盘。槽位纠正统一交给 [ensureEffectiveSlot]。
  String get baseUrl {
    final cur = slotUrl(activeSlot);
    if (cur.isNotEmpty) return cur;
    final other = activeSlot == AddrSlot.lan ? AddrSlot.wan : AddrSlot.lan;
    return slotUrl(other);
  }

  /// 显式纠正当前槽位：读 [baseUrl] 时不再有副作用，改由加载完成 / 切换档案
  /// 等明确时机调用，保证槽位未配置时仍能落到可用地址并持久化。
  Future<void> ensureEffectiveSlot() async {
    if (slotUrl(activeSlot).isNotEmpty) return;
    final other = activeSlot == AddrSlot.lan ? AddrSlot.wan : AddrSlot.lan;
    if (slotUrl(other).isEmpty) return;
    activeSlot = other;
    manualLock = false;
    await _flush();
  }

  String get apiKey => currentProfile?.apiKey ?? '';

  String get profileName => currentProfile?.name ?? '';

  // ---------- 持久化 ----------

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      profiles = _decodeProfiles(p.getString(_kProfiles));
      if (profiles.isEmpty) {
        // 迁移旧版单地址
        final legacyBase = p.getString(_kBaseUrl) ?? '';
        final legacyKey = p.getString(_kApiKey) ?? '';
        if (legacyBase.isNotEmpty || legacyKey.isNotEmpty) {
          profiles = [Profile.fromFlat(legacyBase, legacyKey)];
          currentProfileName = profiles.first.name;
        }
      }
      // ApiKey 改由 SecureStore 承载：旧版明文迁入安全存储，随后重写一次
      // profiles，把 SharedPreferences 里的明文抹掉。
      var needRewrite = false;
      await Future.wait(profiles.map((prof) async {
        if (prof.apiKey.isNotEmpty) {
          await SecureStore.instance.write(prof.name, prof.apiKey);
          needRewrite = true;
        } else {
          final k = await SecureStore.instance.read(prof.name);
          if (k != null && k.isNotEmpty) prof.apiKey = k;
        }
      }));
      if (p.containsKey(_kApiKey)) {
        await p.remove(_kApiKey);
        needRewrite = true;
      }
      if (needRewrite) {
        await p.setString(
          _kProfiles,
          jsonEncode(profiles.map((e) => e.toJson()).toList()),
        );
      }
      final cur = p.getString(_kCurrent) ?? '';
      if (cur.isNotEmpty && profiles.any((e) => e.name == cur)) {
        currentProfileName = cur;
      } else if (profiles.isNotEmpty) {
        currentProfileName = profiles.first.name;
      }
      final ap = p.getString(_kAppearance) ?? 'system';
      appearance = Appearance.values.firstWhere(
        (a) => a.name == ap,
        orElse: () => Appearance.system,
      );
      final slot = p.getString(_kSlot) ?? 'lan';
      activeSlot = slot == 'wan' ? AddrSlot.wan : AddrSlot.lan;
      manualLock = p.getBool(_kManualLock) ?? false;
      lastSwitchReason = p.getString(_kReason) ?? '';
      _safeMode = p.getBool(_kSafeMode) ?? false;
      _biometricLock = p.getBool(_kBiometricLock) ?? false;
      final lang = p.getString(_kLanguage) ?? 'system';
      L10n.preference = AppLanguage.values.firstWhere(
        (e) => e.name == lang,
        orElse: () => AppLanguage.system,
      );
      storageAvailable = true;
    } catch (e) {
      storageAvailable = false;
      profiles = [];
    }
    _loaded = true;
    notifyListeners();
    // 加载完成后显式纠正槽位（原先是 baseUrl getter 隐式改写）。
    await ensureEffectiveSlot();
  }

  static List<Profile> _decodeProfiles(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final arr = jsonDecode(raw);
      if (arr is! List) return [];
      return arr
          .whereType<Map>()
          .map((e) => Profile.fromJson(e.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _flush() async {
    notifyListeners();
    if (!storageAvailable) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(
          _kProfiles, jsonEncode(profiles.map((e) => e.toJson()).toList()));
      await p.setString(_kCurrent, currentProfileName);
      await p.setString(_kAppearance, appearance.name);
      await p.setString(_kSlot, activeSlot.name);
      await p.setBool(_kManualLock, manualLock);
      await p.setString(_kReason, lastSwitchReason);
      await p.setBool(_kSafeMode, _safeMode);
      await p.setBool(_kBiometricLock, _biometricLock);
      await p.setString(_kLanguage, L10n.preference.name);
    } catch (e) {
      storageAvailable = false;
      notifyListeners();
    }
  }

  // ---------- 档案管理 ----------

  Future<void> upsertProfile(Profile p) async {
    final idx = profiles.indexWhere((e) => e.name == p.name);
    if (idx >= 0) {
      profiles[idx] = p;
    } else {
      profiles.add(p);
    }
    currentProfileName = p.name;
    // apiKey 不落 SharedPreferences，单独写安全存储
    if (p.apiKey.isNotEmpty) {
      await SecureStore.instance.write(p.name, p.apiKey);
    }
    await _flush();
  }

  Future<void> removeProfile(String name) async {
    profiles.removeWhere((e) => e.name == name);
    if (currentProfileName == name) {
      currentProfileName = profiles.isEmpty ? '' : profiles.first.name;
    }
    await SecureStore.instance.delete(name);
    await _flush();
  }

  Future<void> switchTo(String name) async {
    if (!profiles.any((e) => e.name == name)) return;
    currentProfileName = name;
    lastLatencyMs = -1;
    await _flush();
    unawaited(autoSelect(tr('切换档案')));
  }

  /// 兼容旧调用：直接写当前档案的单一内网地址 + ApiKey。
  Future<void> saveFlat({String? baseUrl, String? apiKey}) async {
    final p = currentProfile ?? Profile();
    if (baseUrl != null) p.lanUrl = normalizeBase(baseUrl);
    if (apiKey != null) p.apiKey = apiKey;
    if (p.name.isEmpty) p.name = 'Stash';
    await upsertProfile(p);
  }

  Future<void> setAppearance(Appearance mode) async {
    appearance = mode;
    await _flush();
  }

  AppLanguage get language => L10n.preference;

  Future<void> setLanguage(AppLanguage lang) async {
    L10n.preference = lang;
    await _flush();
  }

  /// 切换安全模式（缩略图打码）。
  Future<void> setSafeMode(bool v) async {
    _safeMode = v;
    await _flush();
  }

  /// 切换面容解锁（Face ID / Touch ID）。
  Future<void> setBiometricLock(bool v) async {
    _biometricLock = v;
    if (!v) {
      _unlockedThisSession = false;
    }
    await _flush();
  }

  /// 生物识别验证通过后标记本会话已解锁。
  void markUnlocked() {
    _unlockedThisSession = true;
    notifyListeners();
  }

  /// 需要重新验证（回前台/关闭开关）时重置解锁标记。
  void resetUnlocked() {
    _unlockedThisSession = false;
    notifyListeners();
  }

  // ---------- 选路 ----------

  Future<void> setSlot(AddrSlot slot, bool manual) async {
    if (slotUrl(slot).isEmpty) {
      lastSwitchReason = tr('切换到{slot}失败：该侧地址未配置',
          {'slot': tr(slot.label)});
      notifyListeners();
      return;
    }
    activeSlot = slot;
    manualLock = manual;
    lastLatencyMs = -1;
    lastSwitchReason = manual
        ? tr('已手动锁定{slot}地址', {'slot': tr(slot.label)})
        : tr('已切换到{slot}地址', {'slot': tr(slot.label)});
    await _flush();
  }

  Future<void> restoreAuto() async {
    manualLock = false;
    lastSwitchReason = tr('恢复自动选择（优先内网）');
    await _flush();
    await autoSelect(tr('解除锁定'));
  }

  /// 实测某地址可达性与延迟；可达返回延迟 ms，不可达返回 -2，未配置返回 -1。
  static Future<int> probeLatency(String base, String apiKey) async {
    if (base.isEmpty) return -1;
    final uri = Uri.parse('$base/graphql');
    final client = http.Client();
    final sw = Stopwatch()..start();
    try {
      final resp = await client
          .post(uri,
              headers: {
                'Content-Type': 'application/json',
                if (apiKey.isNotEmpty) 'ApiKey': apiKey,
              },
              body: jsonEncode({
                'query': 'query { version { version } }',
                'variables': <String, dynamic>{}
              }))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode != 200) return -2;
      return sw.elapsedMilliseconds;
    } catch (_) {
      return -2;
    } finally {
      client.close();
    }
  }

  Future<void> probeBoth() async {
    if (_probing) return;
    _probing = true;
    notifyListeners();
    final key = apiKey;
    lanLatencyMs = await probeLatency(lanUrl, key);
    wanLatencyMs = await probeLatency(wanUrl, key);
    lastLatencyMs = activeSlot == AddrSlot.lan ? lanLatencyMs : wanLatencyMs;
    if (lanLatencyMs < 0 && wanLatencyMs < 0) {
      lastSwitchReason = tr('内网与外网地址均不可达（测速）');
    } else if (lastSwitchReason.isEmpty) {
      lastSwitchReason = tr('测速完成');
    }
    _probing = false;
    await _flush();
  }

  Future<void> autoSelect(String reason) async {
    if (_probing) return;
    final lan = lanUrl;
    final wan = wanUrl;
    if (lan.isEmpty && wan.isEmpty) return;
    if (lan.isNotEmpty && wan.isEmpty) {
      if (activeSlot != AddrSlot.lan) {
        activeSlot = AddrSlot.lan;
        lastSwitchReason = tr('仅配置了内网地址');
        await _flush();
      }
      return;
    }
    if (lan.isEmpty && wan.isNotEmpty) {
      if (activeSlot != AddrSlot.wan) {
        activeSlot = AddrSlot.wan;
        lastSwitchReason = tr('仅配置了外网地址');
        await _flush();
      }
      return;
    }
    _probing = true;
    notifyListeners();
    try {
      if (manualLock) {
        lastSwitchReason = tr('已手动锁定{slot}地址（{reason}）',
          {'slot': tr(activeSlot.label), 'reason': reason});
        notifyListeners();
        return;
      }
      final t1 = await probeLatency(lan, apiKey);
      lanLatencyMs = t1;
      if (t1 >= 0) {
        lastLatencyMs = t1;
        if (activeSlot != AddrSlot.lan) {
          activeSlot = AddrSlot.lan;
          lastSwitchReason = tr('内网实测可达，自动切换（{ms}ms）', {'ms': t1});
          await _flush();
        } else {
          lastSwitchReason = tr('内网实测可达（{ms}ms，{reason}）',
              {'ms': t1, 'reason': reason});
          notifyListeners();
        }
        return;
      }
      final t2 = await probeLatency(wan, apiKey);
      wanLatencyMs = t2;
      if (t2 >= 0) {
        lastLatencyMs = t2;
        if (activeSlot != AddrSlot.wan) {
          activeSlot = AddrSlot.wan;
          lastSwitchReason =
            tr('内网不可达，自动切换外网（{ms}ms）', {'ms': t2});
          await _flush();
        } else {
          lastSwitchReason = tr('外网实测可达（{ms}ms）', {'ms': t2});
          notifyListeners();
        }
        return;
      }
      lastSwitchReason = tr('内网与外网地址均不可达');
      await _flush();
    } finally {
      _probing = false;
      notifyListeners();
    }
  }

  void notifyChanged() => notifyListeners();
}

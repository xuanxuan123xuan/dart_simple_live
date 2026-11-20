import 'dart:convert';

import 'package:get/get.dart';
import 'package:simple_live_app/app/constant.dart';
import 'package:simple_live_app/app/sites.dart';
import 'package:simple_live_app/services/local_storage_service.dart';
import 'package:simple_live_core/simple_live_core.dart';

enum KuaishouAccountSlot { primary, secondary }

enum KuaishouCredentialState { unknown, valid, invalid }

enum KuaishouAccountPoolMode { primary, secondary, anonymous }

class KuaishouAccountSession {
  KuaishouAccountSession(this.slot);

  final KuaishouAccountSlot slot;
  String cookie = '';
  String kww = '';
  DateTime? cookieExpiresAt;
  DateTime? loggedInAt;
  DateTime? lastValidatedAt;
  KuaishouCredentialState credentialState = KuaishouCredentialState.unknown;
  DateTime? cooldownUntil;
  DateTime? suspendedUntil;
  String? suspendedReason;
  DateTime? lastDeviceSessionRebuiltAt;

  bool get isConfigured => cookie.trim().isNotEmpty;

  bool isAvailable(DateTime now) {
    if (!isConfigured || credentialState == KuaishouCredentialState.invalid) {
      return false;
    }
    if (suspendedUntil?.isAfter(now) == true ||
        cooldownUntil?.isAfter(now) == true) {
      return false;
    }
    return true;
  }

  Map<String, dynamic> toStateJson() => {
        'credentialState': credentialState.name,
        'loggedInAt': loggedInAt?.millisecondsSinceEpoch,
        'lastValidatedAt': lastValidatedAt?.millisecondsSinceEpoch,
        'cooldownUntil': cooldownUntil?.millisecondsSinceEpoch,
        'suspendedUntil': suspendedUntil?.millisecondsSinceEpoch,
        'suspendedReason': suspendedReason,
        'lastDeviceSessionRebuiltAt':
            lastDeviceSessionRebuiltAt?.millisecondsSinceEpoch,
      };

  Map<String, dynamic> toBackupJson() {
    final portableState = Map<String, dynamic>.from(toStateJson())
      ..remove('lastDeviceSessionRebuiltAt');
    return {
      'cookie': sanitizeKuaishouCredentialCookie(cookie),
      'kww': kww,
      'cookieExpiresAt': cookieExpiresAt?.millisecondsSinceEpoch ?? 0,
      'state': portableState,
    };
  }

  void restoreState(dynamic raw) {
    if (raw is! Map) return;
    DateTime? readDate(String key, {bool isUtc = false}) {
      final value = raw[key];
      final millis = value is num ? value.toInt() : int.tryParse('$value');
      return millis == null || millis <= 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(millis, isUtc: isUtc);
    }

    credentialState = KuaishouCredentialState.values.firstWhere(
      (value) => value.name == raw['credentialState'],
      orElse: () => KuaishouCredentialState.unknown,
    );
    loggedInAt = readDate('loggedInAt');
    lastValidatedAt = readDate('lastValidatedAt');
    cooldownUntil = readDate('cooldownUntil');
    suspendedUntil = readDate('suspendedUntil');
    suspendedReason = raw['suspendedReason']?.toString();
    // This marker is compared across runners/devices, so keep its canonical
    // UTC representation independent of the local timezone.
    lastDeviceSessionRebuiltAt =
        readDate('lastDeviceSessionRebuiltAt', isUtc: true);
  }

  void replaceCredential({
    required String cookie,
    required String kww,
    DateTime? expiresAt,
    DateTime? now,
  }) {
    this.cookie = sanitizeKuaishouCredentialCookie(cookie);
    this.kww = kww;
    cookieExpiresAt = expiresAt;
    loggedInAt = this.cookie.isEmpty ? null : (now ?? DateTime.now());
    lastValidatedAt = null;
    credentialState = KuaishouCredentialState.unknown;
    cooldownUntil = null;
    suspendedUntil = null;
    suspendedReason = null;
    lastDeviceSessionRebuiltAt = null;
  }

  void restoreBackup(dynamic raw) {
    if (raw is! Map) {
      replaceCredential(cookie: '', kww: '');
      return;
    }
    final expiryValue = raw['cookieExpiresAt'];
    final expiryMs = expiryValue is num
        ? expiryValue.toInt()
        : int.tryParse(expiryValue?.toString() ?? '') ?? 0;
    cookie = sanitizeKuaishouCredentialCookie(
      raw['cookie']?.toString() ?? '',
    );
    kww = raw['kww']?.toString() ?? '';
    cookieExpiresAt = expiryMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(expiryMs)
        : resolveKuaishouEmbeddedTokenExpiry(cookie);
    credentialState = KuaishouCredentialState.unknown;
    loggedInAt = null;
    lastValidatedAt = null;
    cooldownUntil = null;
    suspendedUntil = null;
    suspendedReason = null;
    restoreState(raw['state']);
  }
}

class KuaishouAccountService extends GetxService {
  KuaishouAccountService({KuaishouSite? site}) : _siteOverride = site;

  static KuaishouAccountService get instance =>
      Get.find<KuaishouAccountService>();

  static const Duration followRateLimitCooldown = Duration(minutes: 5);
  static const Duration followChallengeCooldown = Duration(minutes: 2);

  final KuaishouSite? _siteOverride;

  final primary = KuaishouAccountSession(KuaishouAccountSlot.primary);
  final secondary = KuaishouAccountSession(KuaishouAccountSlot.secondary);
  final mode = KuaishouAccountPoolMode.primary.obs;
  final hasCookie = false.obs;
  final cookieExpiresAtMs = 0.obs;
  final revision = 0.obs;

  String get cookie => primary.cookie;
  String get kww => primary.kww;
  DateTime? get cookieExpiresAt => primary.cookieExpiresAt;
  KuaishouAccountSession? get activeSession => switch (mode.value) {
        KuaishouAccountPoolMode.primary => primary,
        KuaishouAccountPoolMode.secondary => secondary,
        KuaishouAccountPoolMode.anonymous => null,
      };

  @override
  void onInit() {
    final storedPrimaryCookie = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouCookie,
      '',
    );
    primary.cookie = sanitizeKuaishouCredentialCookie(storedPrimaryCookie);
    primary.kww = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouKww,
      '',
    );
    final primaryExpiry = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouCookieExpiresAt,
      0,
    );
    primary.cookieExpiresAt = primaryExpiry > 0
        ? DateTime.fromMillisecondsSinceEpoch(primaryExpiry)
        : null;
    final storedSecondaryCookie = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouSecondaryCookie,
      '',
    );
    secondary.cookie = sanitizeKuaishouCredentialCookie(storedSecondaryCookie);
    secondary.kww = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouSecondaryKww,
      '',
    );
    final secondaryExpiry = LocalStorageService.instance.getValue(
      LocalStorageService.kKuaishouSecondaryCookieExpiresAt,
      0,
    );
    secondary.cookieExpiresAt = secondaryExpiry > 0
        ? DateTime.fromMillisecondsSinceEpoch(secondaryExpiry)
        : null;
    final state = LocalStorageService.instance.getValue<dynamic>(
      LocalStorageService.kKuaishouAccountPoolState,
      const <String, dynamic>{},
    );
    if (state is Map) {
      primary.restoreState(state['primary']);
      secondary.restoreState(state['secondary']);
      mode.value = KuaishouAccountPoolMode.values.firstWhere(
        (value) => value.name == state['mode'],
        orElse: () => KuaishouAccountPoolMode.primary,
      );
    }
    refreshAvailability();
    _syncLegacyObservables();
    setSite();
    if (primary.cookie != storedPrimaryCookie ||
        secondary.cookie != storedSecondaryCookie) {
      _persist();
    }
    super.onInit();
  }

  void setSite() {
    refreshAvailability();
    _applyActiveSessionToSite();
  }

  KuaishouSite? get _site {
    final override = _siteOverride;
    if (override != null) return override;
    final site = Sites.allSites[Constant.kKuaishou]?.liveSite;
    return site is KuaishouSite ? site : null;
  }

  void _applyActiveSessionToSite() {
    final site = _site;
    if (site == null) return;
    final active = activeSession;
    site.onAccountHealthEvent = null;
    site.onAccountSessionHealthEvent = _handleSiteHealthEvent;
    site.accountFallbackProvider = _provideFallbackSession;
    site.accountFallbackAvailabilityProvider = _hasFallbackSession;
    if (active == null) {
      site.activateAnonymousMode();
    } else {
      site.activateAccountSession(
        sessionKey: active.slot.name,
        cookie: active.cookie,
        kww: active.kww,
      );
    }
  }

  KuaishouAccountFallbackSession? _provideFallbackSession(
    String attemptedSessionKey,
  ) {
    refreshAvailability();
    final attempted = KuaishouAccountSlot.values.firstWhereOrNull(
      (slot) => slot.name == attemptedSessionKey,
    );
    final candidates = attempted == KuaishouAccountSlot.primary
        ? [secondary]
        : attempted == KuaishouAccountSlot.secondary
            ? [primary]
            : [primary, secondary];
    final now = DateTime.now();
    for (final candidate in candidates) {
      if (!candidate.isAvailable(now)) continue;
      return KuaishouAccountFallbackSession(
        sessionKey: candidate.slot.name,
        cookie: candidate.cookie,
        kww: candidate.kww,
      );
    }
    return null;
  }

  bool _hasFallbackSession(String attemptedSessionKey) {
    final attempted = KuaishouAccountSlot.values.firstWhereOrNull(
      (slot) => slot.name == attemptedSessionKey,
    );
    final candidates = attempted == KuaishouAccountSlot.primary
        ? [secondary]
        : attempted == KuaishouAccountSlot.secondary
            ? [primary]
            : [primary, secondary];
    final now = DateTime.now();
    return candidates.any((candidate) => candidate.isAvailable(now));
  }

  void setCookie(String cookie, {String? kww, DateTime? expiresAt}) {
    setCookieForSlot(
      KuaishouAccountSlot.primary,
      cookie,
      kww: kww,
      expiresAt: expiresAt,
    );
  }

  bool setCookieForSlot(
    KuaishouAccountSlot slot,
    String cookie, {
    String? kww,
    DateTime? expiresAt,
  }) {
    final target = sessionFor(slot);
    final credentialCookie = sanitizeKuaishouCredentialCookie(cookie);
    final other = sessionFor(slot == KuaishouAccountSlot.primary
        ? KuaishouAccountSlot.secondary
        : KuaishouAccountSlot.primary);
    if (credentialCookie.trim().isNotEmpty && other.isConfigured) {
      final normalizedCookie = normalizeKuaishouCookie(credentialCookie);
      if (normalizedCookie == normalizeKuaishouCookie(other.cookie)) {
        return false;
      }
      final uid = extractKuaishouAccountUid(credentialCookie);
      final otherUid = extractKuaishouAccountUid(other.cookie);
      if (uid != null && otherUid != null && uid == otherUid) {
        return false;
      }
    }
    target.replaceCredential(
      cookie: credentialCookie,
      kww: kww ?? target.kww,
      expiresAt:
          expiresAt ?? resolveKuaishouEmbeddedTokenExpiry(credentialCookie),
    );
    mode.value = primary.isAvailable(DateTime.now())
        ? KuaishouAccountPoolMode.primary
        : secondary.isAvailable(DateTime.now())
            ? KuaishouAccountPoolMode.secondary
            : KuaishouAccountPoolMode.anonymous;
    _persist();
    _syncLegacyObservables();
    setSite();
    return true;
  }

  void clearCookie() => clearCookieForSlot(KuaishouAccountSlot.primary);

  void clearCookieForSlot(KuaishouAccountSlot slot) {
    sessionFor(slot).replaceCredential(cookie: '', kww: '');
    if ((slot == KuaishouAccountSlot.primary &&
            mode.value == KuaishouAccountPoolMode.primary) ||
        (slot == KuaishouAccountSlot.secondary &&
            mode.value == KuaishouAccountPoolMode.secondary)) {
      _degradeFrom(slot);
    }
    _persist();
    _syncLegacyObservables();
    setSite();
  }

  KuaishouAccountSession sessionFor(KuaishouAccountSlot slot) =>
      slot == KuaishouAccountSlot.primary ? primary : secondary;

  Map<String, dynamic> exportBackupMap() => {
        'version': 1,
        'mode': mode.value.name,
        'slots': {
          'primary': primary.toBackupJson(),
          'secondary': secondary.toBackupJson(),
        },
      };

  void importBackupMap(
    dynamic raw, {
    dynamic legacySettings,
  }) {
    final backup = migrateKuaishouAccountBackup(
      raw,
      legacySettings: legacySettings,
    );
    final slots = backup['slots'];
    if (slots is Map) {
      primary.restoreBackup(slots['primary']);
      secondary.restoreBackup(slots['secondary']);
    }
    if (primary.isConfigured && secondary.isConfigured) {
      final sameCookie = normalizeKuaishouCookie(primary.cookie) ==
          normalizeKuaishouCookie(secondary.cookie);
      final primaryUid = extractKuaishouAccountUid(primary.cookie);
      final secondaryUid = extractKuaishouAccountUid(secondary.cookie);
      if (sameCookie ||
          (primaryUid != null &&
              secondaryUid != null &&
              primaryUid == secondaryUid)) {
        secondary.replaceCredential(cookie: '', kww: '');
      }
    }
    final restoredMode = KuaishouAccountPoolMode.values.firstWhere(
      (value) => value.name == backup['mode'],
      orElse: () => KuaishouAccountPoolMode.primary,
    );
    final now = DateTime.now();
    mode.value = switch (restoredMode) {
      KuaishouAccountPoolMode.primary when primary.isAvailable(now) =>
        KuaishouAccountPoolMode.primary,
      KuaishouAccountPoolMode.secondary when secondary.isAvailable(now) =>
        KuaishouAccountPoolMode.secondary,
      KuaishouAccountPoolMode.anonymous => KuaishouAccountPoolMode.anonymous,
      _ when primary.isAvailable(now) => KuaishouAccountPoolMode.primary,
      _ when secondary.isAvailable(now) => KuaishouAccountPoolMode.secondary,
      _ => KuaishouAccountPoolMode.anonymous,
    };
    _persist();
    _syncLegacyObservables();
    setSite();
  }

  void markCurrentInvalid() {
    final current = activeSession;
    if (current == null) return;
    markInvalid(current.slot);
  }

  void markInvalid(KuaishouAccountSlot slot) {
    final session = sessionFor(slot);
    session.credentialState = KuaishouCredentialState.invalid;
    if (_isSlotActive(slot)) {
      _degradeFrom(slot);
    }
    _persist();
    _syncLegacyObservables();
    setSite();
  }

  void suspendCurrentForDay({required String reason, DateTime? now}) {
    final current = activeSession;
    if (current == null) return;
    suspendForDay(current.slot, reason: reason, now: now);
  }

  void suspendForDay(
    KuaishouAccountSlot slot, {
    required String reason,
    DateTime? now,
  }) {
    final session = sessionFor(slot);
    session.suspendedUntil = nextShanghaiMidnight(now ?? DateTime.now());
    session.suspendedReason = reason;
    if (_isSlotActive(slot)) {
      _degradeFrom(slot);
    }
    _persist();
    _syncLegacyObservables();
    setSite();
  }

  void markRateLimited(
    KuaishouAccountSlot slot, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final session = sessionFor(slot);
    final nextCooldown =
        current.add(KuaishouCooldownEvidenceTracker.rateLimitCooldownDuration);
    if (session.cooldownUntil?.isAfter(nextCooldown) != true) {
      session.cooldownUntil = nextCooldown;
    }
    session.suspendedReason = 'rateLimited';
    if (_isSlotActive(slot)) {
      _degradeFrom(slot);
    }
    _persist();
    _syncLegacyObservables();
    setSite();
  }

  bool canRebuildDeviceSession(
    KuaishouAccountSlot slot, {
    DateTime? now,
  }) {
    final session = sessionFor(slot);
    if (!session.isConfigured) return false;
    final rebuiltAt = session.lastDeviceSessionRebuiltAt;
    return rebuiltAt == null ||
        !_isSameShanghaiDay(rebuiltAt, now ?? DateTime.now());
  }

  List<KuaishouAccountSlot> rebuildDeviceSessions(
    Iterable<String> sessionKeys, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    final rebuilt = <KuaishouAccountSlot>[];
    final site = _site;
    if (site == null) return rebuilt;
    for (final sessionKey in sessionKeys.toSet()) {
      final slot = KuaishouAccountSlot.values.firstWhereOrNull(
        (value) => value.name == sessionKey,
      );
      if (slot == null || !canRebuildDeviceSession(slot, now: current)) {
        continue;
      }
      final session = sessionFor(slot);
      session.cookie = sanitizeKuaishouCredentialCookie(session.cookie);
      if (!site.resetAccountDeviceSession(sessionKey)) continue;
      session.lastDeviceSessionRebuiltAt = current;
      rebuilt.add(slot);
    }
    if (rebuilt.isNotEmpty) {
      _persist();
      _syncLegacyObservables();
    }
    return rebuilt;
  }

  /// Selects a rebuilt slot only for the single post-cooldown recovery probe.
  /// Normal cooldown expiry keeps the currently healthy fallback selected.
  bool activateRebuiltSession(
    KuaishouAccountSlot slot, {
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    refreshAvailability(current);
    final session = sessionFor(slot);
    if (!session.isAvailable(current)) return false;
    mode.value = slot == KuaishouAccountSlot.primary
        ? KuaishouAccountPoolMode.primary
        : KuaishouAccountPoolMode.secondary;
    _persist();
    _syncLegacyObservables();
    _applyActiveSessionToSite();
    return true;
  }

  /// Suspend the account rejected during follow refresh and move the remaining
  /// batch to the other account. False means no healthy fallback remains.
  bool failoverFollowBatch({
    required String attemptedSessionKey,
    required int statusCode,
    DateTime? now,
  }) {
    final slot = KuaishouAccountSlot.values.firstWhereOrNull(
      (value) => value.name == attemptedSessionKey,
    );
    if (slot == null) return false;

    final current = now ?? DateTime.now();
    final session = sessionFor(slot);
    if (statusCode == 401) {
      session.credentialState = KuaishouCredentialState.invalid;
      session.suspendedReason = 'credentialInvalid';
    } else {
      final duration =
          statusCode == 429 ? followRateLimitCooldown : followChallengeCooldown;
      final nextCooldown = current.add(duration);
      if (session.cooldownUntil?.isAfter(nextCooldown) != true) {
        session.cooldownUntil = nextCooldown;
      }
      session.suspendedReason =
          statusCode == 429 ? 'rateLimited' : 'securityChallenge';
    }

    if (_isSlotActive(slot)) {
      _degradeFrom(slot);
    }
    _persist();
    _syncLegacyObservables();
    setSite();

    final fallback = activeSession;
    return fallback != null &&
        fallback.slot != slot &&
        fallback.isAvailable(current);
  }

  void refreshAvailability([DateTime? now]) {
    final current = now ?? DateTime.now();
    final previousMode = mode.value;
    var recovered = false;
    for (final session in [primary, secondary]) {
      if (session.suspendedUntil?.isAfter(current) == false) {
        recovered = recovered || session.suspendedUntil != null;
        session.suspendedUntil = null;
        session.suspendedReason = null;
      }
      if (session.cooldownUntil?.isAfter(current) == false) {
        recovered = recovered || session.cooldownUntil != null;
        session.cooldownUntil = null;
      }
    }
    if (recovered) {
      if (activeSession?.isAvailable(current) != true) {
        mode.value = primary.isAvailable(current)
            ? KuaishouAccountPoolMode.primary
            : secondary.isAvailable(current)
                ? KuaishouAccountPoolMode.secondary
                : KuaishouAccountPoolMode.anonymous;
      }
      _persist();
    } else if (activeSession?.isAvailable(current) != true) {
      if (mode.value == KuaishouAccountPoolMode.primary) {
        _degradeFrom(KuaishouAccountSlot.primary);
      } else if (mode.value == KuaishouAccountPoolMode.secondary) {
        _degradeFrom(KuaishouAccountSlot.secondary);
      } else if (primary.isAvailable(current)) {
        mode.value = KuaishouAccountPoolMode.primary;
      } else if (secondary.isAvailable(current)) {
        mode.value = KuaishouAccountPoolMode.secondary;
      }
    }
    if (!recovered && mode.value != previousMode) {
      _persist();
    }
    if (mode.value != previousMode) {
      // Recovering the pool mode alone is insufficient: KuaishouSite keeps
      // its own active transport. Keep both layers in sync so a request made
      // immediately after cooldown uses and reports the recovered account.
      _applyActiveSessionToSite();
    }
  }

  void _handleSiteHealthEvent(
    String sessionKey,
    KuaishouAccountHealthEvent event,
  ) {
    final slot = KuaishouAccountSlot.values.firstWhereOrNull(
      (value) => value.name == sessionKey,
    );
    if (slot == null) return;
    switch (event) {
      case KuaishouAccountHealthEvent.rateLimited:
        markRateLimited(slot);
        return;
      case KuaishouAccountHealthEvent.securityChallenge:
        suspendForDay(slot, reason: event.name);
        return;
      case KuaishouAccountHealthEvent.credentialInvalid:
        markInvalid(slot);
        return;
    }
  }

  bool _isSlotActive(KuaishouAccountSlot slot) =>
      (slot == KuaishouAccountSlot.primary &&
          mode.value == KuaishouAccountPoolMode.primary) ||
      (slot == KuaishouAccountSlot.secondary &&
          mode.value == KuaishouAccountPoolMode.secondary);

  void _degradeFrom(KuaishouAccountSlot slot) {
    mode.value = degradeKuaishouMode(
      current: slot == KuaishouAccountSlot.primary
          ? KuaishouAccountPoolMode.primary
          : KuaishouAccountPoolMode.secondary,
      secondaryAvailable: secondary.isAvailable(DateTime.now()),
    );
  }

  void _syncLegacyObservables() {
    hasCookie.value = primary.isConfigured;
    cookieExpiresAtMs.value =
        primary.cookieExpiresAt?.millisecondsSinceEpoch ?? 0;
    revision.value++;
  }

  void _persist() {
    primary.cookie = sanitizeKuaishouCredentialCookie(primary.cookie);
    secondary.cookie = sanitizeKuaishouCredentialCookie(secondary.cookie);
    final storage = LocalStorageService.instance;
    storage.setValue(LocalStorageService.kKuaishouCookie, primary.cookie);
    storage.setValue(LocalStorageService.kKuaishouKww, primary.kww);
    storage.setValue(
      LocalStorageService.kKuaishouCookieExpiresAt,
      primary.cookieExpiresAt?.millisecondsSinceEpoch ?? 0,
    );
    storage.setValue(
      LocalStorageService.kKuaishouSecondaryCookie,
      secondary.cookie,
    );
    storage.setValue(LocalStorageService.kKuaishouSecondaryKww, secondary.kww);
    storage.setValue(
      LocalStorageService.kKuaishouSecondaryCookieExpiresAt,
      secondary.cookieExpiresAt?.millisecondsSinceEpoch ?? 0,
    );
    storage.setValue(LocalStorageService.kKuaishouAccountPoolState, {
      'mode': mode.value.name,
      'primary': primary.toStateJson(),
      'secondary': secondary.toStateJson(),
    });
  }
}

bool _isSameShanghaiDay(DateTime first, DateTime second) {
  final firstShanghai = first.toUtc().add(const Duration(hours: 8));
  final secondShanghai = second.toUtc().add(const Duration(hours: 8));
  return firstShanghai.year == secondShanghai.year &&
      firstShanghai.month == secondShanghai.month &&
      firstShanghai.day == secondShanghai.day;
}

DateTime nextShanghaiMidnight(DateTime now) {
  final utc = now.toUtc();
  final shanghai = utc.add(const Duration(hours: 8));
  return DateTime.utc(shanghai.year, shanghai.month, shanghai.day + 1)
      .subtract(const Duration(hours: 8))
      .toLocal();
}

String normalizeKuaishouCookie(String cookie) {
  final parts = cookie
      .split(';')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList()
    ..sort();
  return parts.join(';');
}

String? extractKuaishouAccountUid(String cookie) {
  final values = <String, String>{};
  for (final part in cookie.split(';')) {
    final item = part.trim();
    final index = item.indexOf('=');
    if (index <= 0) {
      continue;
    }
    values[item.substring(0, index).trim().toLowerCase()] =
        item.substring(index + 1).trim();
  }
  for (final name in const [
    'userId',
    'user_id',
    'uid',
    'kuaishou.user.id',
  ]) {
    final value = values[name.toLowerCase()];
    if (value != null && RegExp(r'^[A-Za-z0-9_-]{4,64}$').hasMatch(value)) {
      return value;
    }
  }
  return null;
}

Map<String, dynamic> migrateKuaishouAccountBackup(
  dynamic raw, {
  dynamic legacySettings,
}) {
  final source = raw is Map ? raw : const <String, dynamic>{};
  final explicitSlots = source['slots'];
  if (explicitSlots is Map) {
    return {
      'version': 1,
      'mode': source['mode']?.toString() ?? 'primary',
      'slots': {
        'primary': _copyKuaishouSlotBackup(explicitSlots['primary']),
        'secondary': _copyKuaishouSlotBackup(explicitSlots['secondary']),
      },
    };
  }

  final settings =
      legacySettings is Map ? legacySettings : const <String, dynamic>{};
  final poolState = settings[LocalStorageService.kKuaishouAccountPoolState];
  final state = poolState is Map ? poolState : const <String, dynamic>{};
  return {
    'version': 1,
    'mode': state['mode']?.toString() ?? 'primary',
    'slots': {
      'primary': {
        'cookie': source['cookie']?.toString() ?? '',
        'kww': source['kww']?.toString() ?? '',
        'cookieExpiresAt': source['cookieExpiresAt'] ?? 0,
        'state': state['primary'],
      },
      'secondary': {
        'cookie': settings[LocalStorageService.kKuaishouSecondaryCookie]
                ?.toString() ??
            '',
        'kww':
            settings[LocalStorageService.kKuaishouSecondaryKww]?.toString() ??
                '',
        'cookieExpiresAt':
            settings[LocalStorageService.kKuaishouSecondaryCookieExpiresAt] ??
                0,
        'state': state['secondary'],
      },
    },
  };
}

Map<String, dynamic> _copyKuaishouSlotBackup(dynamic raw) {
  if (raw is! Map) {
    return const {
      'cookie': '',
      'kww': '',
      'cookieExpiresAt': 0,
      'state': null,
    };
  }
  return {
    'cookie': raw['cookie']?.toString() ?? '',
    'kww': raw['kww']?.toString() ?? '',
    'cookieExpiresAt': raw['cookieExpiresAt'] ?? 0,
    'state': raw['state'],
  };
}

KuaishouAccountPoolMode degradeKuaishouMode({
  required KuaishouAccountPoolMode current,
  required bool secondaryAvailable,
}) {
  if (current == KuaishouAccountPoolMode.primary && secondaryAvailable) {
    return KuaishouAccountPoolMode.secondary;
  }
  return KuaishouAccountPoolMode.anonymous;
}

/// Returns an exact expiry only when an authentication cookie embeds a
/// standard JWT-style `exp` value. Opaque Kuaishou tokens deliberately return
/// null rather than inventing a lifetime that the server did not expose.
DateTime? resolveKuaishouEmbeddedTokenExpiry(String cookie) {
  final values = <String, String>{};
  for (final part in cookie.split(';')) {
    final item = part.trim();
    final index = item.indexOf('=');
    if (index <= 0) {
      continue;
    }
    values[item.substring(0, index).trim()] = item.substring(index + 1).trim();
  }
  for (final name in const [
    'kuaishou.live.web_st',
    'kuaishou.server.web_st',
    'kuaishou.live.web_at',
    'passToken',
  ]) {
    final expiry = _decodeTokenExpiry(values[name] ?? '');
    if (expiry != null) {
      return expiry;
    }
  }
  return null;
}

DateTime? _decodeTokenExpiry(String rawToken) {
  if (rawToken.isEmpty) {
    return null;
  }
  String token;
  try {
    token = Uri.decodeComponent(rawToken);
  } catch (_) {
    token = rawToken;
  }
  final parts = token.split('.');
  if (parts.length < 2) {
    return null;
  }
  try {
    final normalized = base64Url.normalize(parts[1]);
    final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
    if (payload is! Map) {
      return null;
    }
    final rawExpiry = payload['exp'] ??
        payload['expiresAt'] ??
        payload['expireAt'] ??
        payload['expiration'];
    final numericExpiry = rawExpiry is num
        ? rawExpiry.toInt()
        : int.tryParse(rawExpiry?.toString() ?? '');
    if (numericExpiry == null || numericExpiry <= 0) {
      return null;
    }
    final milliseconds =
        numericExpiry < 100000000000 ? numericExpiry * 1000 : numericExpiry;
    final expiry = DateTime.fromMillisecondsSinceEpoch(milliseconds);
    // Reject nonsensical payload values instead of surfacing a bogus date.
    if (expiry.year < 2020 || expiry.year > 2200) {
      return null;
    }
    return expiry;
  } catch (_) {
    return null;
  }
}

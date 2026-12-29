import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/hub_api.dart';
import '../data/hub_auth_client.dart';
import '../data/hub_local_session_store.dart';

final hubAuthClientProvider = Provider<HubAuthClient>((ref) => HubAuthClient());
final hubLocalSessionStoreProvider = Provider<HubLocalSessionStore>(
  (ref) => HubLocalSessionStore(),
);
final hubSignInProvider =
    AsyncNotifierProvider<HubSignInController, HubSession?>(
      HubSignInController.new,
    );

class HubSession {
  const HubSession({
    required this.company,
    required this.user,
    required this.outlets,
    required this.verifiedAt,
    required this.expiresAt,
    this.selectedOutletId,
    this.offline = false,
  });
  final HubCompany company;
  final String user;
  final List<HubOutlet> outlets;
  final String? selectedOutletId;
  final DateTime verifiedAt;
  final DateTime expiresAt;
  final bool offline;
  bool get isValid {
    final now = DateTime.now().toUtc();
    return !now.isBefore(verifiedAt) && now.isBefore(expiresAt);
  }
}

class HubSignInController extends AsyncNotifier<HubSession?> {
  String? _token;
  Timer? _expiryTimer;
  Future<void> _storageWork = Future.value();
  int _generation = 0;
  String? get token => _token;

  @override
  Future<HubSession?> build() async {
    ref.onDispose(() => _expiryTimer?.cancel());
    final generation = _generation;
    try {
      final stored = await ref
          .read(hubLocalSessionStoreProvider)
          .read(environment: HubApi.base.toString());
      if (stored == null || generation != _generation) return null;
      _token = stored.token;
      final session = HubSession(
        company: HubCompany(id: stored.companyId, name: stored.companyName),
        user: stored.user,
        outlets: stored.outlets.isNotEmpty
            ? stored.outlets
            : [
                if (stored.outletId.isNotEmpty)
                  HubOutlet(
                    stored.outletId,
                    stored.outletName,
                    stored.companyId,
                  ),
              ],
        selectedOutletId: stored.outletId.isEmpty ? null : stored.outletId,
        verifiedAt: stored.verifiedAt,
        expiresAt: stored.expiresAt,
        offline: stored.token == null,
      );
      _scheduleExpiry(session.expiresAt);
      return session;
    } on Exception {
      // Fail closed when secure storage cannot restore a scope.
      return null;
    }
  }

  void _scheduleExpiry(DateTime expiresAt) {
    _expiryTimer?.cancel();
    final remaining = expiresAt.difference(DateTime.now().toUtc());
    _expiryTimer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      unawaited(signOut().catchError((Object _) {}));
    });
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _storageWork.then(
      (_) => action(),
      onError: (Object _) => action(),
    );
    _storageWork = next;
    return next;
  }

  Future<void> signIn(String email, String password, String licenseKey) async {
    if (state.isLoading) return;
    final generation = ++_generation;
    _token = null;
    _expiryTimer?.cancel();
    state = const AsyncLoading();
    try {
      // A failed login must not restore an earlier user's cached scope.
      final store = ref.read(hubLocalSessionStoreProvider);
      await _enqueue(store.clear);
      if (generation != _generation) return;
      final client = ref.read(hubAuthClientProvider);
      final company = await client.validateLicense(licenseKey);
      final login = await client.signInWithExpiry(
        email: email,
        password: password,
        licenseKey: licenseKey,
      );
      final user = await client.verifyUser(login.token);
      final verifiedAt = DateTime.now().toUtc();
      final outlets = await client.fetchOutlets(login.token);
      if (generation != _generation) return;
      final expiresAt =
          login.expiresAt ?? verifiedAt.add(HubLocalSessionStore.offlineLimit);
      if (!expiresAt.isAfter(verifiedAt)) {
        throw const HubException('Session expired. Sign in again.');
      }
      _token = login.token;
      _scheduleExpiry(expiresAt);
      final session = HubSession(
        company: company,
        user: user['name'] as String,
        outlets: List.unmodifiable(
          outlets.where((outlet) => outlet.companyId == company.id),
        ),
        verifiedAt: verifiedAt,
        expiresAt: expiresAt,
      );
      await _enqueue(() => store.save(_storedSession(session)));
      if (generation != _generation) return;
      state = AsyncData(session);
    } on HubException catch (error) {
      if (generation == _generation) {
        state = AsyncError(error, StackTrace.current);
      }
    } on Exception {
      if (generation == _generation) {
        state = AsyncError(
          const HubException('Sign-in could not be completed.'),
          StackTrace.current,
        );
      }
    }
  }

  void selectOutlet(String? id) {
    final session = state.asData?.value;
    if (session == null ||
        !session.isValid ||
        id == null ||
        !session.outlets.any(
          (outlet) => outlet.id == id && outlet.companyId == session.company.id,
        )) {
      return;
    }
    state = AsyncData(
      HubSession(
        company: session.company,
        user: session.user,
        outlets: session.outlets,
        selectedOutletId: id,
        verifiedAt: session.verifiedAt,
        expiresAt: session.expiresAt,
        offline: session.offline,
      ),
    );
  }

  Future<void> markSynchronized(String companyId, String outletId) async {
    final session = state.asData?.value;
    if (session == null ||
        session.offline ||
        !session.isValid ||
        session.company.id != companyId ||
        session.selectedOutletId != outletId) {
      return;
    }
    final outlet = session.outlets
        .where(
          (outlet) => outlet.id == outletId && outlet.companyId == companyId,
        )
        .firstOrNull;
    if (outlet == null) return;
    final store = ref.read(hubLocalSessionStoreProvider);
    await _enqueue(() => store.save(_storedSession(session)));
  }

  HubLocalSession _storedSession(HubSession session) {
    final outlet = session.outlets
        .where((o) => o.id == session.selectedOutletId)
        .firstOrNull;
    return HubLocalSession(
      environment: HubApi.base.toString(),
      companyId: session.company.id,
      companyName: session.company.name,
      outletId: outlet?.id ?? '',
      outletName: outlet?.name ?? '',
      user: session.user,
      token: _token,
      outlets: session.outlets,
      verifiedAt: session.verifiedAt,
      expiresAt: session.expiresAt,
    );
  }

  Future<void> signOut() async {
    ++_generation;
    _token = null;
    _expiryTimer?.cancel();
    state = const AsyncData(null);
    final store = ref.read(hubLocalSessionStoreProvider);
    await _enqueue(store.clear);
  }
}

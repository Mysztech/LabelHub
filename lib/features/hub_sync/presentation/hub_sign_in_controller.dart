import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/hub_auth_client.dart';

final hubAuthClientProvider = Provider<HubAuthClient>((ref) => HubAuthClient());
final hubSignInProvider =
    AsyncNotifierProvider<HubSignInController, HubSession?>(
      HubSignInController.new,
    );

class HubSession {
  const HubSession({
    required this.company,
    required this.user,
    required this.outlets,
    this.selectedOutletId,
  });
  final HubCompany company;
  final String user;
  final List<HubOutlet> outlets;
  final String? selectedOutletId;
}

class HubSignInController extends AsyncNotifier<HubSession?> {
  String? _token;
  String? get token => _token;
  @override
  HubSession? build() => null;

  Future<void> signIn(String email, String password, String licenseKey) async {
    if (state.isLoading) return;
    _token = null;
    state = const AsyncLoading();
    try {
      final client = ref.read(hubAuthClientProvider);
      final company = await client.validateLicense(licenseKey);
      final token = await client.signIn(
        email: email,
        password: password,
        licenseKey: licenseKey,
      );
      final user = await client.verifyUser(token);
      final outlets = await client.fetchOutlets(token);
      _token = token;
      state = AsyncData(
        HubSession(
          company: company,
          user: user['name'] as String,
          outlets: List.unmodifiable(
            outlets.where((outlet) => outlet.companyId == company.id),
          ),
        ),
      );
    } on HubException catch (error) {
      state = AsyncError(error, StackTrace.current);
    } on Exception {
      state = AsyncError(
        const HubException('Sign-in could not be completed.'),
        StackTrace.current,
      );
    }
  }

  void selectOutlet(String? id) {
    final session = state.asData?.value;
    if (session == null ||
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
      ),
    );
  }

  void signOut() {
    _token = null;
    state = const AsyncData(null);
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/database_provider.dart';
import '../../hub_sync/data/hub_api.dart';
import '../../hub_sync/presentation/hub_sign_in_controller.dart';
import '../data/record_repository.dart';

/// Missing, loading or expired authorization exposes local records only.
final catalogueRepositoryProvider = FutureProvider<RecordRepository>((
  ref,
) async {
  final auth = ref.watch(hubSignInProvider);
  final session = auth.asData?.value;
  final active =
      session != null &&
      session.isValid &&
      session.selectedOutletId != null &&
      session.outlets.any(
        (outlet) =>
            outlet.id == session.selectedOutletId &&
            outlet.companyId == session.company.id,
      );
  final database = await ref.watch(appDatabaseProvider.future);
  return RecordRepository(
    database,
    environment: active ? HubApi.base.toString() : null,
    companyId: active ? session.company.id : null,
    outletId: active ? session.selectedOutletId : null,
    scopeIsValid: () {
      final current = ref.read(hubSignInProvider).asData?.value;
      return active && identical(current, session) && current!.isValid;
    },
  );
});

/// Products can show records from every outlet in the current authorized session.
final productsRepositoryProvider = FutureProvider<RecordRepository>((
  ref,
) async {
  final auth = ref.watch(hubSignInProvider);
  final session = auth.asData?.value;
  final active =
      session != null &&
      session.isValid &&
      session.selectedOutletId != null &&
      session.outlets.any(
        (outlet) =>
            outlet.id == session.selectedOutletId &&
            outlet.companyId == session.company.id,
      );
  final database = await ref.watch(appDatabaseProvider.future);
  return RecordRepository(
    database,
    environment: active ? HubApi.base.toString() : null,
    companyId: active ? session.company.id : null,
    outletId: active ? session.selectedOutletId : null,
    additionalOutlets: active
        ? {
            for (final outlet in session.outlets)
              if (outlet.companyId == session.company.id)
                outlet.id: outlet.name,
          }
        : const {},
    scopeIsValid: () {
      final current = ref.read(hubSignInProvider).asData?.value;
      return active && identical(current, session) && current!.isValid;
    },
  );
});

import 'dart:convert';
import 'dart:io';

import 'package:labelhub/features/hub_sync/data/hub_auth_client.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_price_diagnostic.dart';
import 'package:labelhub/features/hub_sync/data/hub_outlet_prices_client.dart';

String readInput(String label, {bool secret = false}) {
  stdout.write(label);
  if (secret) {
    if (!stdin.hasTerminal) {
      throw const FormatException('A terminal is required for secrets.');
    }
    stdin.echoMode = false;
  }
  try {
    final value = stdin.readLineSync();
    if (value == null || value.trim().isEmpty) {
      throw const FormatException('Input required.');
    }
    return secret ? value : value.trim();
  } finally {
    if (secret) {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }
}

Future<void> main() async {
  try {
    final email = readInput('Hub email: ');
    final password = readInput('Hub password: ', secret: true);
    final license = readInput('Hub license key: ', secret: true);
    final auth = HubAuthClient();
    final company = await auth.validateLicense(license);
    final login = await auth.signInWithExpiry(
      email: email,
      password: password,
      licenseKey: license,
    );
    await auth.verifyUser(login.token);
    final outlets = await auth.fetchOutlets(login.token);
    String outletId(String name) {
      final matches = outlets
          .where(
            (o) =>
                o.companyId == company.id &&
                o.name.trim().toUpperCase() == name,
          )
          .toList();
      if (matches.length != 1) {
        throw FormatException(
          'Cannot uniquely identify $name in this company.',
        );
      }
      return matches.single.id;
    }

    final cafe = outletId('GD CAFE');
    final mart = outletId('GD MART');
    if (cafe == mart) throw const FormatException('Outlet IDs must differ.');
    final result = await HubOutletPriceDiagnostic(HubOutletPricesClient()).scan(
      token: login.token,
      itemId: '01m4da9fen5245daphka6ggxp1',
      outletIds: {cafe, mart},
    );
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'status': result.complete ? 'all reported pages read' : 'incomplete',
        'pages_scanned': result.pagesScanned,
        'last_page': result.lastPage,
        'reason': result.reason,
        'note':
            'Reading all reported pages does not prove a consistent backend snapshot or effective prices.',
        'matches': result.matches,
      }),
    );
    if (!result.complete) exitCode = 1;
  } on FormatException catch (error) {
    stderr.writeln('Diagnostic stopped: ${error.message}');
    exitCode = 1;
  } on Exception {
    stderr.writeln('Diagnostic stopped: authentication or request failed.');
    exitCode = 1;
  }
}

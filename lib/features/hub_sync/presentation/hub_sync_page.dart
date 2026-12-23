import 'package:flutter/material.dart';
import '../../../core/presentation/widgets/app_page_content.dart';
import '../../../core/presentation/widgets/page_heading.dart';
import 'hub_sync_card.dart';

class HubSyncPage extends StatelessWidget {
  const HubSyncPage({super.key});
  @override
  Widget build(BuildContext context) => const AppPageContent(
    children: [
      PageHeading(
        title: 'Sync from MYSZTECH Hub',
        description: 'Sign in and choose an outlet to sync products.',
      ),
      SizedBox(height: 20),
      HubSyncCard(),
    ],
  );
}

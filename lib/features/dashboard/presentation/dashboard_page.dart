import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/database/database_provider.dart';
import '../../../core/presentation/widgets/app_page_content.dart';
import '../../printing/data/printer_profile_repository.dart';
import '../../hub_sync/presentation/hub_sign_in_controller.dart';
import '../../printing/domain/entities/printer_profile.dart';
import '../../records/presentation/catalogue_repository_provider.dart';
import '../../records/domain/entities/catalogue_record.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  _DashboardSnapshot? _snapshot;
  Object? _loadError;
  bool _isLoading = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadDashboard());
  }

  Future<void> _loadDashboard() async {
    if (!mounted) {
      return;
    }
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
      _snapshot = null;
    });
    try {
      final database = await ref.read(appDatabaseProvider.future);
      final printerProfiles = PrinterProfileRepository(database);
      final results = await Future.wait<Object?>(<Future<Object?>>[
        ref
            .read(catalogueRepositoryProvider.future)
            .then((repository) => repository.list()),
        printerProfiles.list(),
        printerProfiles.defaultProfileId(),
      ]);
      final records = results[0]! as List<CatalogueRecord>
        ..sort(
          (CatalogueRecord first, CatalogueRecord second) =>
              second.updatedAt.compareTo(first.updatedAt),
        );
      final profiles = results[1]! as List<PrinterProfile>;
      final defaultProfileId = results[2] as String?;
      PrinterProfile? defaultPrinter;
      for (final profile in profiles) {
        if (profile.id == defaultProfileId) {
          defaultPrinter = profile;
          break;
        }
      }
      if (!mounted || generation != _loadGeneration) {
        return;
      }
      setState(
        () => _snapshot = _DashboardSnapshot(
          records: records,
          defaultPrinter: defaultPrinter,
        ),
      );
    } on Exception catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadError = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(hubSignInProvider, (previous, next) {
      if (previous?.asData?.value != next.asData?.value) _loadDashboard();
    });
    return AppPageContent(
      children: <Widget>[
        if (_isLoading)
          const _DashboardLoadingPanel()
        else if (_loadError != null)
          _DashboardLoadError(onRetry: _loadDashboard)
        else if (_snapshot case final snapshot?) ...<Widget>[
          Text(
            'What would you like to do?',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          _HomeAction(
            icon: Icons.sync,
            title: 'Sync from MYSZTECH Hub',
            subtitle: 'Connect your account and sync outlet products',
            path: '/settings/hub',
            sync: true,
          ),
          const SizedBox(height: 12),
          const _InstallMysztechLink(),
          const SizedBox(height: 16),
          _HomeAction(
            icon: Icons.print_outlined,
            title: 'Print Labels',
            subtitle: 'Select products and print',
            path: '/printing',
            primary: true,
          ),
          const SizedBox(height: 12),
          _HomeAction(
            icon: Icons.upload_file_outlined,
            title: 'Import Products from File',
            subtitle: 'Choose a CSV or Excel file',
            path: '/imports',
          ),
          const SizedBox(height: 12),
          _HomeAction(
            icon: Icons.add_box_outlined,
            title: 'Add Product Manually',
            subtitle: 'Enter one product',
            path: '/records/add',
          ),
          const SizedBox(height: 12),
          _HomeAction(
            icon: Icons.print_outlined,
            title: 'Connect Printer',
            subtitle: snapshot.defaultPrinter == null
                ? 'Set up a printer'
                : 'Default: ${snapshot.defaultPrinter!.name}',
            path: '/settings/printers',
          ),
          const SizedBox(height: 16),
          Builder(
            builder: (context) {
              final session = ref.watch(hubSignInProvider).asData?.value;
              final outlets = session?.outlets.where(
                (outlet) => outlet.id == session.selectedOutletId,
              );
              final outlet = outlets == null || outlets.isEmpty
                  ? 'No outlet selected'
                  : outlets.first.name;
              return Text(
                'Outlet: $outlet | ${snapshot.records.length} products',
                style: Theme.of(context).textTheme.bodySmall,
              );
            },
          ),
          if (snapshot.records.isNotEmpty) ...<Widget>[
            const SizedBox(height: 20),
            _RecentRecordsCard(records: snapshot.recentRecords),
          ],
        ],
      ],
    );
  }
}

class _InstallMysztechLink extends StatelessWidget {
  const _InstallMysztechLink();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        "Don't have a MYSZTECH account?",
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: AppTheme.navy,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 8),
      Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [Color(0xFF0284C7), Color(0xFF38BDF8)],
          ),
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
          ),
          onPressed: () => _openPlayStore(context),
          icon: const Icon(Icons.file_download_outlined),
          label: const Text('Install from Play Store'),
        ),
      ),
    ],
  );

  Future<void> _openPlayStore(BuildContext context) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse('https://play.google.com/store/apps/details?id=com.pos.mts'),
        mode: LaunchMode.externalApplication,
      );
    } on Exception {
      opened = false;
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Play.')),
      );
    }
  }
}

class _DashboardSnapshot {
  const _DashboardSnapshot({
    required this.records,
    required this.defaultPrinter,
  });

  final List<CatalogueRecord> records;
  final PrinterProfile? defaultPrinter;

  List<CatalogueRecord> get recentRecords => records.take(3).toList();
}

class _HomeAction extends StatelessWidget {
  const _HomeAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.path,
    this.primary = false,
    this.sync = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String path;
  final bool primary;
  final bool sync;
  @override
  Widget build(BuildContext context) => Card(
    color: primary ? AppTheme.primary : Colors.white,
    clipBehavior: Clip.antiAlias,
    child: Ink(
      decoration: sync
          ? const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFFFF6D2D), Color(0xFFFF9800)],
              ),
            )
          : primary
          ? const BoxDecoration(gradient: AppTheme.navyGradient)
          : null,
      child: ListTile(
        minVerticalPadding: 12,
        leading: Icon(
          icon,
          color: primary || sync ? Colors.white : AppTheme.primary,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: primary || sync ? Colors.white : AppTheme.navy,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(
            color: sync
                ? Colors.white
                : primary
                ? Colors.white70
                : AppTheme.mutedInk,
          ),
        ),
        trailing: Icon(
          Icons.chevron_right,
          color: primary || sync ? Colors.white : AppTheme.mutedInk,
        ),
        onTap: () => context.push(path),
      ),
    ),
  );
}

class _RecentRecordsCard extends StatelessWidget {
  const _RecentRecordsCard({required this.records});

  final List<CatalogueRecord> records;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Recently updated',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Latest changes in your product catalogue.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.mutedInk,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/records'),
                  child: const Text('View all'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (var index = 0; index < records.length; index++) ...<Widget>[
              _RecentRecordRow(record: records[index]),
              if (index < records.length - 1)
                const Divider(height: 1, color: AppTheme.border),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecentRecordRow extends StatelessWidget {
  const _RecentRecordRow({required this.record});

  final CatalogueRecord record;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Open ${record.name}',
      child: InkWell(
        onTap: () => context.push('/records/${record.id}'),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      record.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'SKU ${record.reference} / ${_updatedLabel(record.updatedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: AppTheme.mutedInk),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.mutedInk),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardLoadingPanel extends StatelessWidget {
  const _DashboardLoadingPanel();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: SizedBox(
        height: 220,
        child: Center(child: CircularProgressIndicator()),
      ),
    );
  }
}

class _DashboardLoadError extends StatelessWidget {
  const _DashboardLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Dashboard could not be loaded',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Your locally stored records have not been changed.',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppTheme.mutedInk),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}

String _updatedLabel(DateTime updatedAt) {
  final now = DateTime.now().toUtc();
  final date = updatedAt.toUtc();
  final difference = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(date.year, date.month, date.day));
  if (difference.inDays <= 0) {
    return 'updated today';
  }
  if (difference.inDays == 1) {
    return 'updated yesterday';
  }
  if (difference.inDays < 7) {
    return 'updated ${difference.inDays} days ago';
  }
  const monthNames = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final year = date.year == now.year ? '' : ' ${date.year}';
  return 'updated ${monthNames[date.month - 1]} ${date.day}$year';
}

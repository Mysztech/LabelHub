import 'package:flutter/material.dart';

class PrimaryNavigationDestination {
  const PrimaryNavigationDestination({required this.icon, required this.label});
  final IconData icon;
  final String label;
}

class PrimaryNavigationBar extends StatelessWidget {
  const PrimaryNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });
  final List<PrimaryNavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: selectedIndex,
    onDestinationSelected: onSelected,
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    destinations: [
      for (final destination in destinations)
        NavigationDestination(
          icon: Icon(destination.icon),
          label: destination.label,
        ),
    ],
  );
}

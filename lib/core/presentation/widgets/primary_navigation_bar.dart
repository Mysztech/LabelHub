import 'package:flutter/material.dart';

class PrimaryNavigationDestination {
  const PrimaryNavigationDestination({
    required this.icon,
    required this.label,
    this.prominent = false,
  });
  final IconData icon;
  final String label;
  final bool prominent;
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
    height: 88,
    selectedIndex: selectedIndex,
    onDestinationSelected: onSelected,
    labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
    destinations: [
      for (final destination in destinations)
        NavigationDestination(
          icon: destination.prominent
              ? Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    destination.icon,
                    size: 30,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                )
              : Icon(destination.icon),
          selectedIcon: destination.prominent
              ? Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).colorScheme.onPrimary,
                      width: 2,
                    ),
                  ),
                  child: Icon(
                    destination.icon,
                    size: 30,
                    color: Theme.of(context).colorScheme.onPrimary,
                  ),
                )
              : Icon(destination.icon),
          label: destination.label,
        ),
    ],
  );
}

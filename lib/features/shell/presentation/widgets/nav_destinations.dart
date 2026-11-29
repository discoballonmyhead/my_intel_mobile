import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:lucide_icons_flutter/lucide_icons_400.dart';

/// One definition of the tab set, shared by the bottom bar and the nav rail so
/// they can never drift apart.
class NavDestination {
  const NavDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.showsUnreadBadge = false,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// Wraps the icon in the inbox unread-count badge.
  final bool showsUnreadBadge;
}

/// Lucide line icons: a thin stroke (300) normally, a bolder one (400) on the
/// tab you're on. Intel's radar echoes the radar on the sign-in screen.
const List<NavDestination> shellDestinations = [
  NavDestination(
    label: 'Feed',
    icon: LucideIcons300.house,
    selectedIcon: LucideIcons400.house,
  ),
  NavDestination(
    label: 'Intel',
    icon: LucideIcons300.radar,
    selectedIcon: LucideIcons400.radar,
  ),
  // NavDestination(
  //   label: 'Live',
  //   icon: LucideIcons300.radio,
  //   selectedIcon: LucideIcons400.radio,
  // ),
  NavDestination(
    label: 'Messages',
    icon: LucideIcons300.messageSquareText,
    selectedIcon: LucideIcons400.messageSquareText,
    showsUnreadBadge: true,
  ),
  NavDestination(
    label: 'Profile',
    icon: LucideIcons300.circleUserRound,
    selectedIcon: LucideIcons400.circleUserRound,
  ),
];

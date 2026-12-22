import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '/data/labs.dart';
import '/state/session.dart';
import '/state/update_checker.dart';
import '/theme.dart';

/// The frame around every browsing screen: sidebar, search and profile.
/// On narrow windows the sidebar becomes a drawer.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1080;
    return Scaffold(
      drawer: wide ? null : Drawer(width: 270, child: _Sidebar(location)),
      body: Row(
        children: [
          if (wide) SizedBox(width: 250, child: _Sidebar(location)),
          Expanded(
            child: Column(
              children: [
                _TopBar(showMenu: !wide),
                const _UpdateBanner(),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The state of the content update, on every page: new content, the
/// download's progress, or "reopen to finish".
class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner();

  @override
  Widget build(BuildContext context) {
    final updates = context.watch<UpdateChecker>();
    if (!updates.showBanner) return const SizedBox.shrink();
    final percent = ((updates.fraction ?? 0) * 100).floor();
    final (icon, message, action) = switch (updates.status) {
      UpdateStatus.downloading => (
        Icons.downloading,
        updates.retrying != null
            ? 'Downloading new lessons: $percent%. Waiting for the connection…'
            : 'Downloading new lessons: $percent%. You can keep using the app.',
        'View',
      ),
      UpdateStatus.paused => (
        Icons.pause_circle_outline,
        'The lesson download is paused at $percent%.',
        'Continue',
      ),
      UpdateStatus.readyToInstall => (
        Icons.restart_alt,
        'New lessons are downloaded. Close and reopen the app to finish installing them.',
        null,
      ),
      UpdateStatus.failed => (
        Icons.error_outline,
        'The lesson download stopped. Nothing downloaded so far is lost.',
        'View',
      ),
      _ => (
        Icons.cloud_download_outlined,
        'New lessons are available on the website.',
        'Download update',
      ),
    };
    return Material(
      color: const Color(0xFFE7F8F0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(
              children: [
                Icon(icon, color: Brand.success),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if (action != null)
                  FilledButton(
                    onPressed: () {
                      if (updates.status == UpdateStatus.paused) {
                        updates.download();
                      }
                      context.go(
                        updates.status == UpdateStatus.available
                            ? '/updates?download=1'
                            : '/updates',
                      );
                    },
                    child: Text(action),
                  ),
                IconButton(
                  tooltip: 'Hide',
                  onPressed: updates.dismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          if (updates.status == UpdateStatus.downloading)
            LinearProgressIndicator(minHeight: 3, value: updates.fraction),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.showMenu});

  final bool showMenu;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final profile = session.profile;
    return Container(
      height: 84,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: Brand.ink,
        image: DecorationImage(
          image: AssetImage('assets/images/pattern.png'),
          fit: BoxFit.cover,
        ),
      ),
      child: Row(
        children: [
          if (showMenu)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconButton(
                tooltip: 'Menu',
                icon: const Icon(Icons.menu, color: Colors.white),
                onPressed: () => Scaffold.of(context).openDrawer(),
              ),
            ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: TextField(
                readOnly: true,
                onTap: () => context.go('/search'),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Search lessons and topics',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          const Spacer(),
          if (profile != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: Brand.blue,
                    child: Text(
                      initials(profile.name),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(
                      profile.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton.icon(
              onPressed: session.signOut,
              icon: const Icon(Icons.logout_outlined, size: 18),
              label: const Text('Sign out'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
                overlayColor: Colors.white.withValues(alpha: 0.12),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.55)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                minimumSize: const Size(0, 44),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String initials(String name) {
  final words = name.trim().split(RegExp(r'\s+'));
  return words
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => String.fromCharCode(w.runes.first).toUpperCase())
      .join();
}

class _Sidebar extends StatelessWidget {
  const _Sidebar(this.location);

  final String location;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return Material(
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Brand.navy, Brand.slate],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: BrandName(),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: _GradePicker(session: session),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                children: [
                  _NavItem(
                    'All grades',
                    Icons.home_outlined,
                    '/landing',
                    location,
                  ),
                  _NavItem(
                    'My grade',
                    Icons.school_outlined,
                    '/home',
                    location,
                  ),
                  _NavItem(
                    'My progress',
                    Icons.insights_outlined,
                    '/progress',
                    location,
                  ),
                  _NavItem(
                    'Update lessons',
                    Icons.system_update_alt,
                    '/updates',
                    location,
                  ),
                  if (!context.read<LabLibrary>().isEmpty)
                    _NavItem(
                      'Virtual labs',
                      Icons.science_outlined,
                      '/labs',
                      location,
                    ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(12, 20, 12, 8),
                    child: Text(
                      'Subjects',
                      style: TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  for (final s in session.gradeSubjects)
                    _NavItem(
                      s.name,
                      subjectStyle(s.name).$1,
                      '/subject/${s.syllabusId}',
                      location,
                      badge: s.lessonIds.length,
                      badgeColor: subjectStyle(s.name).$2,
                    ),
                ],
              ),
            ),
            const Divider(color: Color(0x33475569), height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: _NavItem(
                'Settings',
                Icons.settings_outlined,
                '/settings',
                location,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Image.asset(
                  'assets/images/zictalogo.png',
                  height: 48,
                  semanticLabel: 'ZICTA',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BrandName extends StatelessWidget {
  const BrandName({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    final home = context.read<Session>().profile == null ? '/' : '/landing';
    return Tooltip(
      message: 'Go to home',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          mouseCursor: SystemMouseCursors.click,
          onTap: () => context.go(home),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Semantics(
              button: true,
              label: 'Go to home',
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/images/mark.png', height: size),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        text: 'zedElearning',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: size * 0.52,
                          height: 1.2,
                          fontWeight: FontWeight.w800,
                        ),
                        children: [
                          TextSpan(
                            text: '\nOffline',
                            style: TextStyle(
                              color: Brand.green,
                              fontSize: size * 0.36,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GradePicker extends StatelessWidget {
  const _GradePicker({required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(10),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: session.gradeId,
        isExpanded: true,
        dropdownColor: const Color(0xFF334155),
        iconEnabledColor: Colors.white,
        style: const TextStyle(
          fontFamily: 'Figtree',
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        items: [
          for (final g in session.grades)
            DropdownMenuItem(value: g.id, child: Text(g.name)),
        ],
        onChanged: (id) {
          if (id == null || id == session.gradeId) return;
          session.setGrade(id);
          context.go('/home');
        },
      ),
    ),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem(
    this.label,
    this.icon,
    this.path,
    this.location, {
    this.badge,
    this.badgeColor,
  });

  final String label;
  final IconData icon;
  final String path;
  final String location;
  final int? badge;
  final Color? badgeColor;

  @override
  Widget build(BuildContext context) {
    final selected = location == path;
    final color = selected ? Brand.navy : const Color(0xFFE2E8F0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: Colors.white,
        hoverColor: Colors.white.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(icon, color: color, size: 22),
        horizontalTitleGap: 12,
        title: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: badge == null
            ? null
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$badge',
                  semanticsLabel: '$badge lessons',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
        onTap: () {
          final scaffold = Scaffold.maybeOf(context);
          if (scaffold?.isDrawerOpen ?? false) scaffold!.closeDrawer();
          context.go(path);
        },
      ),
    );
  }
}

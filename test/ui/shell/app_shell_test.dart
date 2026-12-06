import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/task_reminders.dart';
import 'package:missionfit/ui/shell/app_shell.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/app_theme.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';

Future<void> _pumpAppShellAndCheckTabs(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final router = GoRouter(
    initialLocation: '/bugun',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          for (final path in ['/bugun', '/antrenman', '/kalori', '/gorevler', '/profil'])
            StatefulShellBranch(
              routes: [GoRoute(path: path, builder: (_, _) => const SizedBox())],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        autoTaskSyncProvider.overrideWith((ref) {}),
        taskRemindersSyncProvider.overrideWith((ref) {}),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: buildThemeData(MfTheme.build(ThemeFamily.canli, Brightness.dark, AccentColor.yesil)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull, reason: 'Başlangıç sekmesinde taşma olmamalı');

  for (final tab in shellTabs) {
    await tester.tap(find.byIcon(tab.icon));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '${tab.label} sekmesinde taşma olmamalı');
  }
}

void main() {
  testWidgets('bottom bar no overflow at 360 dp textScale 2.0', (t) async {
    await _pumpAppShellAndCheckTabs(t, size: const Size(360, 800), textScale: 2.0);
  });

  testWidgets('bottom bar no overflow at 400 dp textScale 1.3', (t) async {
    await _pumpAppShellAndCheckTabs(t, size: const Size(400, 800), textScale: 1.3);
  });
}

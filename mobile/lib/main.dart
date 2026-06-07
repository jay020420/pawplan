import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'api/api_client.dart';
import 'services/local_notification_service.dart';
import 'services/session_store.dart';

part 'features/shell/pawplan_root.dart';
part 'features/auth/auth_screen.dart';
part 'features/onboarding/onboarding_screen.dart';
part 'features/today/today_tab.dart';
part 'features/records/records_tab.dart';
part 'features/health/health_tab.dart';
part 'features/reports/reports_tab.dart';
part 'features/editors/editors.dart';
part 'shared/theme.dart';
part 'shared/widgets.dart';
part 'shared/dialogs.dart';
part 'shared/formatters.dart';

/// Flutter 바인딩과 로컬 알림 서비스를 초기화한 뒤 PawPlan 앱을 실행합니다.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final notifications = LocalNotificationService();
  await notifications.initialize();
  runApp(
    PawPlanApp(
      apiClient: ApiClient(),
      notifications: notifications,
      sessionStore: SessionStore(),
    ),
  );
}

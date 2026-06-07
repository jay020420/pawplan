// 이 파일은 모바일 기기 안에서 돌봄 알림을 예약하고 취소하는 로컬 알림 서비스입니다.
// 플랫폼별 알림 초기화, 시간대 처리, 알림 ID 규칙을 감싸 화면 코드가 직접 플러그인을 다루지 않게 합니다.
// 알림 반복 규칙이나 권한 요청 방식을 바꿀 때는 실제 기기 동작을 함께 확인해야 합니다.

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/api_models.dart';

@visibleForTesting
// 서버의 돌봄 일정 한 건에서 실제 기기 알림으로 예약할 값을 뽑아낸 모델입니다.
// 테스트에서는 이 구조만 검증하면 OS 알림 플러그인을 직접 실행하지 않고도 알림 정책을 확인할 수 있습니다.
class CareReminderPlan {
  // 실제 OS 알림 예약에 필요한 필드를 한 객체로 묶습니다.
  // 테스트에서는 이 생성자를 통해 계산 결과가 제목, 시각, 긴급도까지 올바른지 검증합니다.
  const CareReminderPlan({
    required this.id,
    required this.title,
    required this.body,
    required this.scheduledAt,
    required this.scheduleType,
    required this.urgency,
    required this.delivery,
    this.critical = false,
  });

  final int id;
  final String title;
  final String body;
  final DateTime scheduledAt;
  final String scheduleType;
  final String urgency;
  final String delivery;
  final bool critical;
}

// 로컬 알림 플러그인을 감싸는 서비스입니다.
// 화면은 일정 목록만 넘기고, 이 서비스가 플랫폼 지원 여부와 알림 예약 세부 사항을 처리합니다.
class LocalNotificationService {
  // 알림 플러그인과 활성화 여부를 주입받아 서비스 인스턴스를 만듭니다.
  // 테스트에서는 가짜 플러그인이나 enabled=false를 넣어 실제 OS 알림 호출 없이 정책 계산만 확인할 수 있습니다.
  LocalNotificationService({
    FlutterLocalNotificationsPlugin? plugin,
    bool enabled = true,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _enabled = enabled;

  final FlutterLocalNotificationsPlugin _plugin;
  final bool _enabled;
  bool _initialized = false;

  // 앱 시작 시 알림 플러그인과 시간대 데이터를 초기화합니다.
  // 웹에서는 로컬 알림을 지원하지 않으므로 조용히 빠져나가 테스트와 브라우저 실행을 방해하지 않습니다.
  Future<void> initialize() async {
    if (!_enabled || kIsWeb) return;
    tz_data.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Seoul'));

    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: android,
      iOS: darwin,
      macOS: darwin,
    );
    await _plugin.initialize(settings: settings);

    await _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();

    _initialized = true;
  }

  // 서버에서 내려온 pending 일정 목록을 현재 기기의 로컬 알림 예약으로 동기화합니다.
  // 단순성을 위해 기존 예약을 모두 지운 뒤 최신 일정 기준으로 다시 예약합니다.
  Future<void> syncCareReminders(List<CareSchedule> schedules) async {
    if (!_canScheduleOnThisPlatform || !_initialized) return;
    await _plugin.cancelAll();

    for (final reminder in buildCareReminderPlan(schedules)) {
      await _plugin.zonedSchedule(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        scheduledDate: tz.TZDateTime.from(reminder.scheduledAt, tz.local),
        notificationDetails: _notificationDetails(critical: reminder.critical),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  // 방문 리포트 생성이 끝났을 때 즉시 알림을 띄웁니다.
  // 장기 예약이 아니라 사용자의 방금 실행한 작업에 대한 완료 피드백입니다.
  Future<void> showReportReady(String dogName) async {
    if (!_canScheduleOnThisPlatform || !_initialized) return;
    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title: '방문 리포트 생성 완료',
      body: '$dogName 병원 방문 리포트를 확인할 수 있습니다.',
      notificationDetails: _notificationDetails(critical: false),
    );
  }

  // 중요 알림과 일반 알림의 채널, 중요도, 우선순위를 나눕니다.
  // Android에서는 채널 설정이 사용자 알림 노출 강도에 직접 영향을 줍니다.
  NotificationDetails _notificationDetails({required bool critical}) {
    final android = AndroidNotificationDetails(
      critical ? 'pawplan_critical_care' : 'pawplan_care',
      critical ? 'PawPlan critical care' : 'PawPlan care reminders',
      channelDescription: critical
          ? 'Important care plan reminders and missed recurring schedules'
          : 'Care schedule reminders generated on device',
      importance: critical ? Importance.max : Importance.high,
      priority: critical ? Priority.max : Priority.high,
    );
    const darwin = DarwinNotificationDetails();
    return NotificationDetails(android: android, iOS: darwin, macOS: darwin);
  }

  // 현재 플랫폼에서 실제 예약 알림을 사용할 수 있는지 확인합니다.
  // 지원하지 않는 플랫폼에서는 서비스 메서드가 아무 일도 하지 않게 만들어 앱 흐름을 단순화합니다.
  bool get _canScheduleOnThisPlatform {
    return !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
  }

  // 서버 ID처럼 동적인 값을 플랫폼 알림 ID로 안전하게 변환합니다.
  // 알림 플러그인이 요구하는 양수 정수 범위를 넘지 않도록 마스크를 적용합니다.
  static int? _stableNotificationId(Object? value) {
    if (value is int) return value & 0x7fffffff;
    if (value is num) return value.toInt() & 0x7fffffff;
    if (value is String) return int.tryParse(value)?.remainder(0x7fffffff);
    return null;
  }

  // 날짜 비교를 시각이 아닌 하루 단위로 하기 위한 정규화 함수입니다.
  // 오늘 할 일과 지난 일을 판단할 때 시간 차이 때문에 오판하지 않게 합니다.
  static DateTime _startOfDay(DateTime date) {
    return DateTime(date.year, date.month, date.day);
  }

  // 일정 타입과 우선순위에 맞춰 며칠 전, 몇 시에 알릴지 결정합니다.
  // 서버의 careReminderPolicy와 같은 제품 의도를 모바일 로컬 예약에 맞게 구현합니다.
  static ({List<int> leadDays, int hour, int minute, String delivery})
  _policyFor(String scheduleType, String priority) {
    final highPriority = priority == 'high';
    if (scheduleType == 'vaccine' || scheduleType == 'checkup') {
      return (
        leadDays: highPriority ? [7, 1, 0] : [3, 0],
        hour: 9,
        minute: 0,
        delivery: highPriority ? 'push_candidate' : 'local',
      );
    }
    if (scheduleType == 'heartworm' || scheduleType == 'medication') {
      return (
        leadDays: highPriority ? [1, 0] : [0],
        hour: 8,
        minute: 0,
        delivery: highPriority ? 'push_candidate' : 'local',
      );
    }
    if (scheduleType == 'deworming') {
      return (
        leadDays: [3, 0],
        hour: 9,
        minute: 0,
        delivery: highPriority ? 'push_candidate' : 'local',
      );
    }
    return (
      leadDays: highPriority ? [1, 0] : [0],
      hour: scheduleType == 'grooming' ? 10 : 9,
      minute: 0,
      delivery: 'local',
    );
  }

  // 하나의 일정에서 여러 알림 슬롯을 만들 수 있으므로 일정 ID와 슬롯 번호를 합쳐 고유 ID를 만듭니다.
  static int _notificationId(int scheduleId, int slot) {
    return ((scheduleId % 100000000) * 10 + slot) & 0x7fffffff;
  }

  // 담당자 라벨은 서버 carePlan 메타데이터를 우선하고, 없으면 기존 assigneeName을 사용합니다.
  // 알림 본문에서 누가 처리할 일인지 바로 알 수 있게 만드는 표시용 헬퍼입니다.
  static String _responsibleLabel(CareSchedule schedule) {
    final carePlan = schedule['carePlan'] as JsonMap?;
    final label = carePlan?['responsibleLabel'] as String?;
    if (label != null && label.isNotEmpty) return '담당: $label';
    final assignee = schedule['assigneeName'] as String?;
    if (assignee != null && assignee.isNotEmpty) return '담당: $assignee';
    return '담당자 확인 필요';
  }

  // JSON에서 넘어온 숫자 값을 안전하게 int로 바꿉니다.
  // 서버 직렬화 방식이나 테스트 더블에 따라 int, num, String이 섞일 수 있습니다.
  static int? _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  @visibleForTesting
  // 일정 목록을 실제 예약할 알림 계획 목록으로 변환합니다.
  // 지난 일정은 즉시 확인 알림으로, 미래 일정은 leadDays 정책에 맞춰 예약 후보를 만듭니다.
  static List<CareReminderPlan> buildCareReminderPlan(
    List<CareSchedule> schedules, {
    DateTime? now,
    int limit = 20,
  }) {
    final effectiveNow = now ?? DateTime.now();
    final reminders = <CareReminderPlan>[];
    final today = _startOfDay(effectiveNow);

    for (final schedule in schedules) {
      if (reminders.length >= limit) break;
      if (schedule['status'] != null && schedule['status'] != 'pending') {
        continue;
      }
      if (schedule['reminderEnabled'] == false) continue;

      final dueDateText = schedule['dueDate'] as String?;
      final scheduleId = _stableNotificationId(schedule['id']);
      if (dueDateText == null || scheduleId == null) continue;

      final dueDate = DateTime.tryParse(dueDateText)?.toLocal();
      if (dueDate == null) continue;

      final title = schedule['title'] as String? ?? '돌봄 일정';
      final scheduleType = schedule['scheduleType'] as String? ?? 'custom';
      final priority = schedule['priority'] as String? ?? 'medium';
      final dueDay = _startOfDay(dueDate);
      final overdueDays = today.difference(dueDay).inDays;
      final repeatCycleDays = _asInt(schedule['repeatCycleDays']);
      final repeatFailureThreshold = repeatCycleDays == null
          ? 3
          : (repeatCycleDays * 0.1).ceil().clamp(2, 7);
      final responsible = _responsibleLabel(schedule);

      if (overdueDays > 0) {
        final repeatedMiss = overdueDays >= repeatFailureThreshold;
        reminders.add(
          CareReminderPlan(
            id: _notificationId(scheduleId, 8),
            title: repeatedMiss ? '반복 케어 점검 필요' : '지난 케어 일정 확인',
            body: repeatedMiss
                ? '$title 일정이 $overdueDays일 지났습니다. 완료/건너뛰기와 $responsible.'
                : '$title 일정 예정일이 지났습니다. $responsible.',
            scheduledAt: effectiveNow.add(const Duration(minutes: 5)),
            scheduleType: scheduleType,
            urgency: repeatedMiss ? 'missed_repeated' : 'overdue',
            delivery: 'push_candidate',
            critical: true,
          ),
        );
        if (reminders.length >= limit) break;
        continue;
      }

      final policy = _policyFor(scheduleType, priority);
      for (var index = 0; index < policy.leadDays.length; index++) {
        if (reminders.length >= limit) break;
        final leadDays = policy.leadDays[index];
        final reminderDay = dueDay.subtract(Duration(days: leadDays));
        final reminderAt = DateTime(
          reminderDay.year,
          reminderDay.month,
          reminderDay.day,
          policy.hour,
          policy.minute,
        );
        if (!reminderAt.isAfter(effectiveNow)) continue;
        final isDueDay = leadDays == 0;
        final critical =
            priority == 'high' || policy.delivery == 'push_candidate';
        final timing = isDueDay ? '오늘' : '$leadDays일 후';
        reminders.add(
          CareReminderPlan(
            id: _notificationId(scheduleId, index),
            title: critical ? '중요 케어 일정' : '케어 일정 알림',
            body: '$timing $title 일정을 챙겨야 합니다. $responsible.',
            scheduledAt: reminderAt,
            scheduleType: scheduleType,
            urgency: isDueDay ? 'due_today' : 'upcoming',
            delivery: critical ? 'push_candidate' : 'local',
            critical: critical,
          ),
        );
      }
    }

    return reminders;
  }
}

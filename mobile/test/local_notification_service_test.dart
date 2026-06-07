// 이 파일은 로컬 알림 서비스의 예약 계산과 플러그인 호출 경계를 검증하는 테스트입니다.
// 실제 OS 알림을 띄우지 않고도 알림 ID와 시간 처리 로직이 맞는지 확인합니다.
// 알림 정책을 바꿀 때는 기기 테스트 전에 이 단위 테스트로 기본 동작을 빠르게 확인합니다.

import 'package:flutter_test/flutter_test.dart';
import 'package:pawplan_mobile/models/api_models.dart';
import 'package:pawplan_mobile/services/local_notification_service.dart';

// 로컬 알림 정책 계산을 검증하는 단위 테스트 진입점입니다.
// 실제 OS 알림을 예약하지 않고 buildCareReminderPlan의 결과만 비교해 플랫폼 의존성을 줄입니다.
void main() {
  // 알림이 꺼진 일정과 이미 완료된 일정은 예약 후보에서 제외되어야 합니다.
  // 이 테스트는 실제 OS 알림 없이 순수 계산 결과만 확인합니다.
  test('buildCareReminderPlan filters disabled and non-pending schedules', () {
    final now = DateTime(2026, 4, 26, 7);
    final reminders = LocalNotificationService.buildCareReminderPlan([
      CareSchedule({
        'id': 1,
        'title': '심장사상충 예방',
        'dueDate': '2026-04-26',
        'scheduleType': 'heartworm',
        'status': 'pending',
        'reminderEnabled': true,
      }),
      CareSchedule({
        'id': 2,
        'title': '알림 꺼짐',
        'dueDate': '2026-04-26',
        'status': 'pending',
        'reminderEnabled': false,
      }),
      CareSchedule({
        'id': 3,
        'title': '완료 일정',
        'dueDate': '2026-04-26',
        'status': 'completed',
        'reminderEnabled': true,
      }),
    ], now: now);

    expect(reminders, hasLength(1));
    expect(reminders.first.id, 10);
    expect(reminders.first.title, '케어 일정 알림');
    expect(reminders.first.scheduledAt, DateTime(2026, 4, 26, 8));
  });

  // 알림 예약 수는 제한값을 넘어가면 안 됩니다.
  // 일정이 많아도 플러그인에 과도한 예약 요청을 보내지 않는지 확인합니다.
  test('buildCareReminderPlan limits scheduled reminders', () {
    final schedules = List.generate(
      25,
      (index) => CareSchedule({
        'id': index + 1,
        'title': '일정 $index',
        'dueDate': '2026-04-27',
        'status': 'pending',
        'reminderEnabled': true,
      }),
    );

    final reminders = LocalNotificationService.buildCareReminderPlan(
      schedules,
      now: DateTime(2026, 4, 26, 8),
      limit: 20,
    );

    expect(reminders, hasLength(20));
    expect(reminders.first.id, 10);
    expect(reminders.last.id, 200);
  });

  // 일정 타입과 우선순위에 따라 사전 알림 날짜가 달라집니다.
  // 고우선순위 검진은 7일 전, 1일 전, 당일 알림을 모두 생성해야 합니다.
  test('buildCareReminderPlan uses type-specific advance reminders', () {
    final reminders = LocalNotificationService.buildCareReminderPlan([
      CareSchedule({
        'id': 31,
        'title': '정기 건강검진',
        'dueDate': '2026-05-10',
        'scheduleType': 'checkup',
        'priority': 'high',
        'status': 'pending',
        'reminderEnabled': true,
        'carePlan': {'responsibleLabel': '나'},
      }),
    ], now: DateTime(2026, 5, 1, 8));

    expect(reminders, hasLength(3));
    expect(reminders.map((item) => item.scheduledAt), [
      DateTime(2026, 5, 3, 9),
      DateTime(2026, 5, 9, 9),
      DateTime(2026, 5, 10, 9),
    ]);
    expect(reminders.every((item) => item.critical), isTrue);
    expect(reminders.first.delivery, 'push_candidate');
    expect(reminders.first.body, contains('담당: 나'));
  });

  // 반복 일정이 기준 이상 지연되면 일반 지연보다 강한 알림으로 격상합니다.
  // missed_repeated 상태는 이후 서버 푸시 후보와도 연결될 수 있어 별도로 검증합니다.
  test('buildCareReminderPlan escalates missed recurring schedules', () {
    final reminders = LocalNotificationService.buildCareReminderPlan([
      CareSchedule({
        'id': 41,
        'title': '심장사상충 예방',
        'dueDate': '2026-04-22',
        'scheduleType': 'heartworm',
        'priority': 'high',
        'repeatCycleDays': 30,
        'status': 'pending',
        'reminderEnabled': true,
      }),
    ], now: DateTime(2026, 4, 26, 8));

    expect(reminders, hasLength(1));
    expect(reminders.first.id, 418);
    expect(reminders.first.title, '반복 케어 점검 필요');
    expect(reminders.first.urgency, 'missed_repeated');
    expect(reminders.first.delivery, 'push_candidate');
    expect(reminders.first.critical, isTrue);
    expect(reminders.first.scheduledAt, DateTime(2026, 4, 26, 8, 5));
  });
}

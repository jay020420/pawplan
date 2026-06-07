// 이 파일은 Flutter 앱의 주요 사용자 흐름을 실제 위젯 상호작용으로 검증하는 통합 테스트입니다.
// 로그인부터 화면 이동과 입력까지 사용자가 보는 경로를 따라가며 회귀를 잡습니다.
// 화면 텍스트나 버튼 구조를 바꾸면 테스트가 의도한 사용자 행동을 여전히 반영하는지 확인해야 합니다.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pawplan_mobile/api/api_client.dart';
import 'package:pawplan_mobile/main.dart';
import 'package:pawplan_mobile/services/local_notification_service.dart';
import 'package:pawplan_mobile/services/session_store.dart';

const _configuredApiBaseUrl = String.fromEnvironment('API_BASE_URL');
final _apiBaseUrl = _configuredApiBaseUrl.isNotEmpty
    ? _configuredApiBaseUrl
    : resolveDefaultApiBaseUrl();

// 실제 API와 Flutter 화면을 함께 움직이며 핵심 사용자 흐름을 검증하는 통합 테스트 진입점입니다.
// 기록 생성/수정/삭제, 일정 관리, 리포트 생성까지 MVP 회귀 위험이 큰 경로를 순서대로 확인합니다.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // 데모 계정으로 실제 앱을 띄운 뒤 건강 로그, 비용, 병원 방문, 질환, 복약, 일정 흐름을 UI로 검증합니다.
  // 각 테스트 데이터에는 timestamp suffix를 붙이고 tearDown에서 API로 정리해 반복 실행 충돌을 줄입니다.
  testWidgets('demo account can manage records from the new UI', (
    tester,
  ) async {
    final api = ApiClient(baseUrl: _apiBaseUrl);
    final dogId = await _loginDemoAndDogId(api);
    final suffix = DateTime.now().millisecondsSinceEpoch.toString();

    final healthTitle = 'UI 건강 $suffix';
    final updatedHealthTitle = 'UI 건강 수정 $suffix';
    final expenseVendor = 'UI 지출 $suffix';
    final updatedExpenseVendor = 'UI 지출 수정 $suffix';
    final visitHospital = 'UI 병원 $suffix';
    final updatedVisitHospital = 'UI 병원 수정 $suffix';
    addTearDown(() async {
      await _cleanupHealthLogs(api, dogId, [healthTitle, updatedHealthTitle]);
      await _cleanupExpenses(api, dogId, [
        expenseVendor,
        updatedExpenseVendor,
        visitHospital,
        updatedVisitHospital,
      ]);
      await _cleanupMedicalVisits(api, dogId, [
        visitHospital,
        updatedVisitHospital,
      ]);
    });

    await _pumpLoggedInApp(tester);

    await _tapKey(tester, const ValueKey('today-create-health'));
    await _enterTextByKey(
      tester,
      const ValueKey('health-editor-title'),
      healthTitle,
    );
    await _enterTextByKey(tester, const ValueKey('health-editor-value'), '2');
    await _enterTextByKey(
      tester,
      const ValueKey('health-editor-memo'),
      '통합 테스트 건강 메모',
    );
    await _tapKey(tester, const ValueKey('health-editor-save'));
    await _tapKey(tester, const ValueKey('record-success-secondary'));

    final healthLogId = await _waitForRecordId(
      () => api.healthLogs(dogId),
      (item) => item['title'] == healthTitle,
    );

    await _tapKey(tester, const ValueKey('dashboard-tab-records'));
    await _pumpUntilFound(tester, find.text(healthTitle));
    await _openPopupAction(
      tester,
      ValueKey('health-log-menu-$healthLogId'),
      '수정',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('health-editor-title'),
      updatedHealthTitle,
    );
    await _tapKey(tester, const ValueKey('health-editor-save'));
    await _pumpUntilFound(tester, find.text(updatedHealthTitle));

    await _openPopupAction(
      tester,
      ValueKey('health-log-menu-$healthLogId'),
      '삭제',
    );
    await _pumpUntilGone(tester, find.text(updatedHealthTitle));

    await _tapKey(tester, const ValueKey('dashboard-tab-today'));
    await _tapKey(tester, const ValueKey('today-create-expense'));
    await _selectDropdownByKey(
      tester,
      const ValueKey('expense-editor-category'),
      '사료',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('expense-editor-amount'),
      '39000',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('expense-editor-vendor'),
      expenseVendor,
    );
    await _tapKey(tester, const ValueKey('expense-editor-save'));
    await _tapKey(tester, const ValueKey('record-success-secondary'));

    final expenseId = await _waitForRecordId(
      () => api.expenses(dogId),
      (item) =>
          item['vendorName'] == expenseVendor &&
          item['expenseCategory'] == 'food',
    );

    await _tapKey(tester, const ValueKey('dashboard-tab-records'));
    await _pumpUntilFound(tester, find.textContaining(expenseVendor));
    await _openPopupAction(tester, ValueKey('expense-menu-$expenseId'), '수정');
    await _enterTextByKey(
      tester,
      const ValueKey('expense-editor-vendor'),
      updatedExpenseVendor,
    );
    await _enterTextByKey(
      tester,
      const ValueKey('expense-editor-amount'),
      '41000',
    );
    await _tapKey(tester, const ValueKey('expense-editor-save'));
    await _pumpUntilFound(tester, find.textContaining(updatedExpenseVendor));

    await _openPopupAction(tester, ValueKey('expense-menu-$expenseId'), '삭제');
    await _pumpUntilGone(tester, find.textContaining(updatedExpenseVendor));

    await _tapKey(tester, const ValueKey('dashboard-tab-today'));
    await _tapKey(tester, const ValueKey('today-create-visit'));
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-hospital'),
      visitHospital,
    );
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-symptoms'),
      '통합 테스트 증상',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-diagnosis'),
      '통합 테스트 진단',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-treatment'),
      '통합 테스트 처치',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-expense'),
      '53000',
    );
    await _tapKey(tester, const ValueKey('medical-visit-editor-save'));
    await _tapKey(tester, const ValueKey('record-success-secondary'));

    final visitId = await _waitForRecordId(
      () => api.medicalVisits(dogId),
      (item) => item['hospitalName'] == visitHospital,
    );

    await _tapKey(tester, const ValueKey('dashboard-tab-records'));
    await _scrollUntilFound(
      tester,
      find.byKey(ValueKey('medical-visit-menu-$visitId')),
    );

    await _openPopupAction(
      tester,
      ValueKey('medical-visit-menu-$visitId'),
      '수정',
    );
    await _enterTextByKey(
      tester,
      const ValueKey('medical-visit-editor-hospital'),
      updatedVisitHospital,
    );
    await _tapKey(tester, const ValueKey('medical-visit-editor-save'));
    await _pumpUntilFound(tester, find.text(updatedVisitHospital));

    await _openPopupAction(
      tester,
      ValueKey('medical-visit-menu-$visitId'),
      '삭제',
    );
    await _pumpUntilGone(tester, find.text(updatedVisitHospital));

    await _tapKey(tester, const ValueKey('dashboard-tab-reports'));
    await _tapKey(tester, const ValueKey('forecast-recalculate-button'));
    await _waitUntilIdle(tester);
    await _tapKey(tester, const ValueKey('report-generate-button'));
    await _waitUntilIdle(tester);
  });

  testWidgets(
    'demo account can update profile and manage schedules health status and medication',
    (tester) async {
      final api = ApiClient(baseUrl: _apiBaseUrl);
      final dogId = await _loginDemoAndDogId(api);
      final suffix = DateTime.now().millisecondsSinceEpoch.toString();

      final editedDogName = '초코 UI $suffix';
      final scheduleTitle = 'UI 일정 $suffix';
      final updatedScheduleTitle = 'UI 일정 수정 $suffix';
      final conditionName = 'UI 만성질환 $suffix';
      final updatedConditionName = 'UI 만성질환 수정 $suffix';
      final medicationName = 'UI 복약 $suffix';
      final updatedMedicationName = 'UI 복약 수정 $suffix';

      addTearDown(() async {
        await api.updateDog(
          dogId: dogId,
          payload: {
            'name': '초코',
            'breed': '푸들',
            'birthDate': '2021-04-18',
            'sex': 'female',
            'neutered': true,
            'currentWeightKg': 5.4,
            'targetWeightKg': 5.1,
            'activityLevel': 'medium',
            'insuranceStatus': 'none',
            'notes': '특이사항 없는 기본 프로필입니다.',
          },
        );
        await _skipSchedulesByTitle(api, dogId, [
          scheduleTitle,
          updatedScheduleTitle,
        ]);
        await _cleanupConditions(api, dogId, [
          conditionName,
          updatedConditionName,
        ]);
        await _cleanupMedications(api, dogId, [
          medicationName,
          updatedMedicationName,
        ]);
      });

      await _pumpLoggedInApp(tester);

      await _tapKey(tester, const ValueKey('dog-profile-edit-open'));
      await _enterTextByKey(
        tester,
        const ValueKey('dog-editor-name'),
        editedDogName,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('dog-editor-current-weight'),
        '5.6',
      );
      await _tapKey(tester, const ValueKey('dog-editor-save'));
      await _waitForDogName(api, dogId, editedDogName);
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('schedule-create-open')),
      );

      await _tapKey(tester, const ValueKey('schedule-create-open'));
      await _enterTextByKey(
        tester,
        const ValueKey('schedule-editor-title'),
        scheduleTitle,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('schedule-editor-description'),
        '통합 테스트 일정 메모',
      );
      await _tapKey(tester, const ValueKey('schedule-editor-save'));

      final scheduleId = await _waitForRecordId(
        () => api.careSchedules(dogId),
        (item) => item['title'] == scheduleTitle,
      );
      await _refreshActiveScreen(tester);
      await _scrollUntilFound(
        tester,
        find.byKey(ValueKey('schedule-edit-$scheduleId')),
      );
      await _tapKey(tester, ValueKey('schedule-edit-$scheduleId'));
      await _enterTextByKey(
        tester,
        const ValueKey('schedule-editor-title'),
        updatedScheduleTitle,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('schedule-editor-description'),
        '통합 테스트 일정 수정 메모',
      );
      await _tapKey(tester, const ValueKey('schedule-editor-save'));
      await _waitForScheduleTitle(api, dogId, updatedScheduleTitle);
      await _refreshActiveScreen(tester);
      await _scrollUntilFound(
        tester,
        find.byKey(ValueKey('schedule-skip-$scheduleId')),
      );

      await _tapKey(tester, ValueKey('schedule-skip-$scheduleId'));
      await _pumpUntilGone(tester, find.text(updatedScheduleTitle));

      await _tapKey(tester, const ValueKey('dashboard-tab-health-info'));
      await _tapKey(tester, const ValueKey('condition-create-open'));
      await _enterTextByKey(
        tester,
        const ValueKey('condition-editor-name'),
        conditionName,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('condition-editor-notes'),
        '통합 테스트 건강 상태 메모',
      );
      await _tapKey(tester, const ValueKey('condition-editor-save'));
      await _pumpUntilFound(tester, find.text(conditionName));

      final conditionId = await _waitForRecordId(
        () => api.conditions(dogId),
        (item) => item['conditionName'] == conditionName,
      );
      await _openPopupAction(
        tester,
        ValueKey('condition-menu-$conditionId'),
        '수정',
      );
      await _enterTextByKey(
        tester,
        const ValueKey('condition-editor-name'),
        updatedConditionName,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('condition-editor-notes'),
        '통합 테스트 건강 상태 수정 메모',
      );
      await _tapKey(tester, const ValueKey('condition-editor-save'));
      await _pumpUntilFound(tester, find.text(updatedConditionName));

      await _openPopupAction(
        tester,
        ValueKey('condition-menu-$conditionId'),
        '삭제',
      );
      await _pumpUntilGone(tester, find.text(updatedConditionName));

      await _tapKey(tester, const ValueKey('medication-create-open'));
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-name'),
        medicationName,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-dosage'),
        '1정',
      );
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-frequency'),
        '하루 1회',
      );
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-prescribed-by'),
        'UI 동물병원',
      );
      await _tapKey(tester, const ValueKey('medication-editor-save'));
      await _pumpUntilFound(tester, find.text(medicationName));

      final medicationId = await _waitForRecordId(
        () => api.medications(dogId),
        (item) => item['medicationName'] == medicationName,
      );
      await _openPopupAction(
        tester,
        ValueKey('medication-menu-$medicationId'),
        '수정',
      );
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-name'),
        updatedMedicationName,
      );
      await _enterTextByKey(
        tester,
        const ValueKey('medication-editor-dosage'),
        '2정',
      );
      await _tapKey(tester, const ValueKey('medication-editor-save'));
      await _pumpUntilFound(tester, find.text(updatedMedicationName));

      await _openPopupAction(
        tester,
        ValueKey('medication-menu-$medicationId'),
        '삭제',
      );
      await _pumpUntilGone(tester, find.text(updatedMedicationName));
    },
  );
}

// 앱을 테스트용 의존성으로 띄우고 데모 계정 로그인을 완료합니다.
// 세션 저장소를 끄기 때문에 매 테스트가 로그인 화면에서 시작해 초기 상태가 일정합니다.
Future<void> _pumpLoggedInApp(WidgetTester tester) async {
  await tester.pumpWidget(
    PawPlanApp(
      apiClient: ApiClient(baseUrl: _apiBaseUrl),
      notifications: LocalNotificationService(enabled: false),
      sessionStore: SessionStore(enabled: false),
    ),
  );

  await _pumpUntilFound(
    tester,
    find.byKey(const ValueKey('auth-submit-button')),
  );
  await _enterTextByKey(
    tester,
    const ValueKey('auth-email-field'),
    'demo@pawplan.kr',
  );
  await _enterTextByKey(
    tester,
    const ValueKey('auth-password-field'),
    'password123',
  );
  await _tapKey(tester, const ValueKey('auth-submit-button'));
  await _pumpUntilFound(
    tester,
    find.byKey(const ValueKey('dashboard-tab-today')),
  );
  await _pumpUntilFound(tester, find.text('초코'));
}

// API 레벨에서 데모 계정에 로그인하고 첫 번째 반려견 ID를 가져옵니다.
// UI 테스트 중 생성한 기록을 나중에 API로 조회/삭제하기 위한 기준 ID입니다.
Future<int> _loginDemoAndDogId(ApiClient api) async {
  await api.login(email: 'demo@pawplan.kr', password: 'password123');
  final dogs = await api.dogs();
  return _asInt(dogs.first['id'])!;
}

// 카드의 팝업 메뉴를 열고 지정된 액션 텍스트를 누릅니다.
// 수정/삭제 버튼은 PopupMenu 안에 있어 일반 탭 헬퍼와 분리했습니다.
Future<void> _openPopupAction(
  WidgetTester tester,
  Key menuKey,
  String actionText,
) async {
  await _tapKey(tester, menuKey);
  final actionFinder = find.text(actionText);
  await _pumpUntilFound(tester, actionFinder);
  await tester.tap(actionFinder.last);
  await tester.pumpAndSettle();
}

// API 목록을 반복 조회하며 조건에 맞는 새 기록 ID가 생길 때까지 기다립니다.
// 서버 저장과 UI 갱신 사이의 짧은 지연을 흡수해 테스트가 불안정해지지 않게 합니다.
Future<int> _waitForRecordId(
  Future<List<JsonMap>> Function() load,
  // API 목록에서 원하는 항목을 찾는 조건 함수입니다.
  bool Function(JsonMap item) matches, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    try {
      final items = await load();
      final found = items.where(matches);
      if (found.isNotEmpty) {
        return _asInt(found.first['id'])!;
      }
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      continue;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw TestFailure('Timed out waiting for record id');
}

// 테스트가 만든 건강 로그만 제목으로 찾아 삭제합니다.
// 데모 데이터나 다른 테스트 데이터는 건드리지 않도록 suffix가 붙은 제목 목록만 대상으로 삼습니다.
Future<void> _cleanupHealthLogs(
  ApiClient api,
  int dogId,
  List<String> titles,
) async {
  final logs = await api.healthLogs(dogId);
  for (final log in logs.where((item) => titles.contains(item['title']))) {
    final id = _asInt(log['id']);
    if (id != null) await api.deleteHealthLog(id);
  }
}

// 테스트가 만든 비용 기록만 거래처명으로 찾아 삭제합니다.
// 병원 방문 생성 시 함께 만들어진 비용도 같은 정리 경로로 제거합니다.
Future<void> _cleanupExpenses(
  ApiClient api,
  int dogId,
  List<String> vendors,
) async {
  final expenses = await api.expenses(dogId);
  for (final expense in expenses.where(
    (item) => vendors.contains(item['vendorName']),
  )) {
    final id = _asInt(expense['id']);
    if (id != null) await api.deleteExpense(id);
  }
}

// 테스트가 만든 병원 방문 기록만 병원명으로 찾아 삭제합니다.
// 연결된 첨부나 비용 관계 정리는 서버 삭제 API가 처리합니다.
Future<void> _cleanupMedicalVisits(
  ApiClient api,
  int dogId,
  List<String> hospitals,
) async {
  final visits = await api.medicalVisits(dogId);
  for (final visit in visits.where(
    (item) => hospitals.contains(item['hospitalName']),
  )) {
    final id = _asInt(visit['id']);
    if (id != null) await api.deleteMedicalVisit(id);
  }
}

// 테스트가 만든 질환 기록만 이름으로 찾아 삭제합니다.
// 건강 탭 검증 후 다음 실행에 같은 이름이 남지 않도록 정리합니다.
Future<void> _cleanupConditions(
  ApiClient api,
  int dogId,
  List<String> names,
) async {
  final conditions = await api.conditions(dogId);
  for (final condition in conditions.where(
    (item) => names.contains(item['conditionName']),
  )) {
    final id = _asInt(condition['id']);
    if (id != null) await api.deleteCondition(id);
  }
}

// 테스트가 만든 복약 기록만 약 이름으로 찾아 삭제합니다.
// 복약 목록은 데모 데이터가 있으므로 이름 필터 없이 전체 삭제하지 않습니다.
Future<void> _cleanupMedications(
  ApiClient api,
  int dogId,
  List<String> names,
) async {
  final medications = await api.medications(dogId);
  for (final medication in medications.where(
    (item) => names.contains(item['medicationName']),
  )) {
    final id = _asInt(medication['id']);
    if (id != null) await api.deleteMedication(id);
  }
}

// 테스트가 만든 일정만 제목으로 찾아 건너뛰기 처리합니다.
// 일정은 삭제 API가 없으므로 pending 목록에서 빠지도록 skip을 사용합니다.
Future<void> _skipSchedulesByTitle(
  ApiClient api,
  int dogId,
  List<String> titles,
) async {
  final schedules = await api.careSchedules(dogId);
  for (final schedule in schedules.where(
    (item) => titles.contains(item['title']),
  )) {
    final id = _asInt(schedule['id']);
    if (id != null) await api.skipSchedule(id);
  }
}

// 반려견 프로필 이름 수정 결과가 API에 반영될 때까지 기다립니다.
// UI 저장 후 서버 응답과 목록 갱신이 끝났는지 확인하는 동기화 지점입니다.
Future<void> _waitForDogName(
  ApiClient api,
  int dogId,
  String expectedName, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    try {
      final dogs = await api.dogs();
      final dog = dogs.firstWhere(
        (item) => _asInt(item['id']) == dogId,
        orElse: () => Dog(<String, dynamic>{}),
      );
      if (dog['name'] == expectedName) return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      continue;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw TestFailure('Timed out waiting for dog name $expectedName');
}

// 새로 만든 일정 제목이 서버 목록에 나타날 때까지 기다립니다.
// 일정 생성 후 오늘 탭으로 돌아가기 전에 API 상태가 확정되었는지 확인합니다.
Future<void> _waitForScheduleTitle(
  ApiClient api,
  int dogId,
  String expectedTitle, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    try {
      final schedules = await api.careSchedules(dogId);
      if (schedules.any((item) => item['title'] == expectedTitle)) return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      continue;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw TestFailure('Timed out waiting for schedule title $expectedTitle');
}

// 현재 화면을 아래로 당겨 새로고침 제스처를 흉내 냅니다.
// 화면에 CustomScrollView가 없으면 안전하게 아무 것도 하지 않습니다.
Future<void> _refreshActiveScreen(WidgetTester tester) async {
  final scrollView = find.byType(CustomScrollView);
  if (scrollView.evaluate().isEmpty) return;
  await tester.drag(scrollView.first, const Offset(0, 420));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

// 긴 스크롤 화면에서 원하는 요소가 보일 때까지 아래로 이동합니다.
// 대시보드 카드가 많아 화면 밖에 있는 버튼을 안정적으로 찾기 위한 헬퍼입니다.
Future<void> _scrollUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  final scrollView = find.byType(CustomScrollView);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
    if (scrollView.evaluate().isEmpty) continue;
    await tester.drag(scrollView.first, const Offset(0, -320));
    await tester.pumpAndSettle();
  }
  throw TestFailure('Timed out scrolling to $finder');
}

// 지정한 Finder가 위젯 트리에 나타날 때까지 pump를 반복합니다.
// 네트워크 요청과 애니메이션으로 인한 비동기 렌더링을 기다리는 기본 동기화 함수입니다.
Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder');
}

// 지정한 Finder가 사라질 때까지 기다립니다.
// 삭제 후 카드가 목록에서 빠졌는지 확인하는 데 사용합니다.
Future<void> _pumpUntilGone(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty) return;
  }
  throw TestFailure('Timed out waiting for $finder to disappear');
}

// key로 요소를 찾아 화면 안으로 가져온 뒤 탭합니다.
// Flutter 테스트에서 요소가 화면 밖에 있으면 탭이 실패하므로 viewport 보정을 먼저 수행합니다.
Future<void> _tapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await _pumpUntilFound(tester, finder);
  await _waitUntilIdle(tester);
  await _ensureFinderInViewport(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

// key로 입력 필드를 찾아 텍스트를 입력합니다.
// busy 상태가 끝나고 요소가 보이는지 확인한 뒤 입력해 중간 로딩 상태와 충돌하지 않게 합니다.
Future<void> _enterTextByKey(WidgetTester tester, Key key, String text) async {
  final finder = find.byKey(key);
  await _pumpUntilFound(tester, finder);
  await _waitUntilIdle(tester);
  await _ensureFinderInViewport(tester, finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

// DropdownButtonFormField를 열고 표시 텍스트로 옵션을 선택합니다.
// 드롭다운 메뉴는 별도 overlay에 렌더링되므로 열기와 선택을 분리해 기다립니다.
Future<void> _selectDropdownByKey(
  WidgetTester tester,
  Key key,
  String optionText,
) async {
  await _tapKey(tester, key);
  final option = find.text(optionText).last;
  await _pumpUntilFound(tester, option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

// 대상 요소가 실제 화면 영역 안에 들어오도록 보정합니다.
// ensureVisible만으로 부족한 경우 CustomScrollView를 몇 차례 직접 드래그합니다.
Future<void> _ensureFinderInViewport(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  if (_isFinderInViewport(tester, finder)) return;

  final scrollView = find.byType(CustomScrollView);
  if (scrollView.evaluate().isEmpty) return;

  for (var i = 0; i < 12; i++) {
    final center = tester.getCenter(finder);
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final offset = center.dy > size.height
        ? const Offset(0, -260)
        : const Offset(0, 260);
    await tester.drag(scrollView.first, offset);
    await tester.pumpAndSettle();
    if (_isFinderInViewport(tester, finder)) return;
  }
}

// Finder의 중심점이 현재 테스트 뷰포트 안에 있는지 확인합니다.
// 탭 가능 여부를 판단하는 보조 함수입니다.
bool _isFinderInViewport(WidgetTester tester, Finder finder) {
  if (finder.evaluate().isEmpty) return false;
  final center = tester.getCenter(finder);
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  return center.dx >= 0 &&
      center.dx <= size.width &&
      center.dy >= 0 &&
      center.dy <= size.height;
}

// LinearProgressIndicator가 사라질 때까지 기다립니다.
// 루트 busy 상태가 끝난 뒤 다음 UI 조작을 수행해 중복 요청이나 비활성 버튼 탭을 피합니다.
Future<void> _waitUntilIdle(
  WidgetTester tester, {
  Duration timeout = const Duration(seconds: 20),
}) async {
  final loading = find.byType(LinearProgressIndicator);
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (loading.evaluate().isEmpty) return;
  }
  throw TestFailure('Timed out waiting for app to become idle');
}

// API 응답의 ID 값을 int로 정규화합니다.
// 테스트에서는 서버 직렬화 결과가 int, num, String 중 무엇이든 같은 방식으로 처리합니다.
int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

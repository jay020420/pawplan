// 이 파일은 Flutter 앱이 PawPlan 백엔드 API와 통신할 때 사용하는 클라이언트입니다.
// HTTP 요청, 인증 토큰, JSON 직렬화, 응답 모델 변환을 한곳에 모아 화면 코드의 복잡도를 줄입니다.
// 백엔드 응답 필드가 바뀌면 이 파일의 모델과 요청 메서드를 먼저 맞춰야 합니다.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef JsonMap = Map<String, dynamic>;

// 서버가 에러 응답을 보냈을 때 화면 코드가 메시지, 코드, 상태값을 함께 다룰 수 있게 하는 예외입니다.
// 단순 문자열 예외보다 사용자 표시 문구와 디버깅 정보를 분리하기 쉽습니다.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.statusCode});

  final String message;
  final String? code;
  final int? statusCode;

  @override
  // 예외가 문자열로 표시될 때 사용자에게 보여줄 메시지만 반환합니다.
  // SnackBar나 테스트 실패 메시지에서 내부 코드보다 사람이 읽는 문장을 우선 보여주기 위한 형태입니다.
  String toString() => message;
}

// 백엔드 HTTP API를 Dart 메서드로 감싼 클라이언트입니다.
// 화면 위젯은 URL, 헤더, JSON 파싱을 직접 알 필요 없이 이 클래스의 목적별 메서드만 호출합니다.
class ApiClient {
  ApiClient({String? baseUrl, http.Client? httpClient})
    : baseUrl = baseUrl ?? resolveDefaultApiBaseUrl(),
      _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;
  String? _accessToken;

  bool get isAuthenticated => _accessToken != null;
  String? get accessToken => _accessToken;

  // 저장소에서 복원한 토큰이나 로그인 결과 토큰을 클라이언트에 적용합니다.
  // 이후 요청부터 Authorization 헤더가 자동으로 붙습니다.
  void setSessionToken(String? token) {
    _accessToken = token;
  }

  // 로그아웃이나 토큰 만료 시 메모리에 든 인증 정보를 제거합니다.
  // 실제 보안 저장소 정리는 SessionStore가 맡고, 이 메서드는 HTTP 요청 상태만 초기화합니다.
  void clearSession() {
    _accessToken = null;
  }

  // 인증과 사용자 세션 관련 API입니다.
  // login은 성공 시 accessToken을 내부 상태에 저장해 다음 요청부터 인증 요청으로 전환합니다.
  // 새 보호자 계정을 만들고 서버가 내려주는 사용자/토큰 정보를 그대로 반환합니다.
  // 가입 직후에는 루트 상태가 이 응답을 이용해 세션 저장과 반려견 등록 단계 전환을 이어갑니다.
  Future<JsonMap> register({
    required String email,
    required String password,
    required String name,
  }) {
    return _request<JsonMap>(
      'POST',
      '/auth/register',
      body: {'email': email, 'password': password, 'name': name},
    );
  }

  // 기존 계정으로 로그인한 뒤 응답의 accessToken을 클라이언트 내부 상태에 저장합니다.
  // 이후 API 호출은 _request에서 Authorization 헤더를 자동으로 붙여 인증된 요청으로 처리됩니다.
  Future<JsonMap> login({
    required String email,
    required String password,
  }) async {
    final data = await _request<JsonMap>(
      'POST',
      '/auth/login',
      body: {'email': email, 'password': password},
    );
    _accessToken = data['accessToken'] as String?;
    return data;
  }

  // 로그인한 사용자가 접근할 수 있는 반려견 목록을 가져옵니다.
  // 첫 진입과 새로고침 때 선택 가능한 반려견 목록과 기본 선택 대상을 구성하는 데 사용됩니다.
  Future<List<JsonMap>> dogs() async {
    final data = await _request<List<dynamic>>('GET', '/dogs');
    return data.cast<JsonMap>();
  }

  // 현재 저장된 토큰이 유효한지 확인하고 내 사용자 프로필을 조회합니다.
  // 앱 부팅 시 세션 복원 가능 여부를 판별하는 가장 가벼운 인증 확인 요청입니다.
  Future<JsonMap> me() {
    return _request<JsonMap>('GET', '/auth/me');
  }

  // 반려견 프로필과 가족 멤버 관리 API입니다.
  // 앱의 선택 반려견, 삭제 확인, 협업 패널은 이 묶음의 응답을 기준으로 갱신됩니다.
  // 첫 반려견 등록 정보를 서버에 전달해 사용자 계정의 기본 대시보드 데이터를 만듭니다.
  // 온보딩 화면은 이 호출이 끝난 뒤 반려견 목록과 기본 케어 일정을 다시 불러옵니다.
  Future<JsonMap> onboardDog(JsonMap payload) {
    return _request<JsonMap>('POST', '/onboarding/dogs', body: payload);
  }

  // 반려견 기본 프로필을 수정합니다.
  // 이름, 견종, 체중, 메모처럼 예측과 화면 헤더에 필요한 필드를 payload로 넘깁니다.
  Future<JsonMap> updateDog({required int dogId, required JsonMap payload}) {
    return _request<JsonMap>('PATCH', '/dogs/$dogId', body: payload);
  }

  // 반려견 삭제 전에 영향을 받는 일정과 기록 수를 미리 조회합니다.
  // 실제 삭제 버튼을 누르기 전 사용자에게 데이터 손실 범위를 설명하기 위한 안전 확인용 호출입니다.
  Future<JsonMap> dogDeletePreview(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/delete-preview');
  }

  // 선택한 반려견과 연결된 모든 하위 기록을 서버 정책에 따라 삭제합니다.
  // 화면에서는 삭제 후 반려견 목록을 다시 읽어 선택 상태가 빈 값을 가리키지 않게 합니다.
  Future<JsonMap> deleteDog(int dogId) {
    return _request<JsonMap>('DELETE', '/dogs/$dogId');
  }

  // 선택한 반려견에 참여 중인 가족 멤버 목록을 조회합니다.
  // 협업 패널과 담당자 선택 드롭다운은 이 목록의 역할과 표시 이름을 기준으로 렌더링됩니다.
  Future<List<JsonMap>> dogMembers(int dogId) async {
    final data = await _request<List<dynamic>>('GET', '/dogs/$dogId/members');
    return data.cast<JsonMap>();
  }

  // 이메일로 가족 멤버를 초대하거나 기존 사용자를 반려견 멤버로 추가합니다.
  // 역할은 owner/editor/viewer 중 서버가 허용한 값만 전달되어 권한 경계를 유지합니다.
  Future<JsonMap> addDogMember({
    required int dogId,
    required String email,
    required String role,
  }) {
    return _request<JsonMap>(
      'POST',
      '/dogs/$dogId/members',
      body: {'email': email, 'role': role},
    );
  }

  // 이미 등록된 가족 멤버의 역할을 변경합니다.
  // 서버가 owner 최소 1명 유지 같은 협업 규칙을 검증하므로 앱은 결과만 반영합니다.
  Future<JsonMap> updateDogMembership({
    required int membershipId,
    required String role,
  }) {
    return _request<JsonMap>(
      'PATCH',
      '/dog-memberships/$membershipId',
      body: {'role': role},
    );
  }

  // 반려견 협업 목록에서 특정 멤버를 제거합니다.
  // 삭제 후 대시보드와 멤버 목록을 다시 읽어 권한 표시가 오래된 값으로 남지 않게 합니다.
  Future<JsonMap> removeDogMembership(int membershipId) {
    return _request<JsonMap>('DELETE', '/dog-memberships/$membershipId');
  }

  // 선택한 반려견의 대시보드 요약 데이터를 한 번에 가져옵니다.
  // 오늘 일정, 협업 요약, 민감 기록 숨김 개수처럼 여러 화면에서 공유하는 집계값이 들어 있습니다.
  Future<JsonMap> dashboard(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/dashboard');
  }

  // 대시보드와 목록 화면에서 반복적으로 쓰는 읽기 API입니다.
  // 페이지네이션이 있는 응답은 _pagedList로 items 배열만 꺼내 화면이 단순 목록처럼 다루게 합니다.
  // 아직 처리하지 않은 케어 일정을 조회합니다.
  // 오늘 탭과 알림 동기화는 pending 상태 일정만 받아 사용자에게 남은 일을 보여줍니다.
  Future<List<JsonMap>> careSchedules(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/care-schedules?status=pending',
    );
    return data.cast<JsonMap>();
  }

  // 건강 로그 목록을 최신순 페이지 응답에서 꺼내 반환합니다.
  // 체중, 증상, 메모 같은 기록은 비용 예측과 병원 리포트의 원천 데이터가 됩니다.
  Future<List<JsonMap>> healthLogs(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/health-logs?pageSize=50');
    return data;
  }

  // 병원 방문 기록 목록을 조회합니다.
  // 방문 화면 카드, 리포트 생성, 연결된 첨부파일 확인의 기준 목록으로 사용됩니다.
  Future<List<JsonMap>> medicalVisits(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/medical-visits?pageSize=50');
    return data;
  }

  // 특정 병원 방문에 연결된 첨부파일 메타데이터를 가져옵니다.
  // 파일 본문은 별도 다운로드 API로 받아 메모리 사용량과 목록 응답 크기를 분리합니다.
  Future<List<JsonMap>> visitAttachments(int visitId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/medical-visits/$visitId/attachments',
    );
    return data.cast<JsonMap>();
  }

  // 지출 기록 목록을 조회합니다.
  // 비용 탭뿐 아니라 예측 엔진이 실제 지출 패턴을 보정하는 기준 데이터로 사용합니다.
  Future<List<JsonMap>> expenses(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/expenses?pageSize=50');
    return data;
  }

  // 건강, 지출, 방문 기록을 시간순으로 합친 활동 타임라인을 가져옵니다.
  // 화면은 서로 다른 테이블을 직접 합치지 않고 서버가 정렬한 통합 목록만 렌더링합니다.
  Future<List<JsonMap>> timeline(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/timeline?pageSize=60');
    return data;
  }

  // 가족 협업 활동 로그를 조회합니다.
  // 누가 어떤 기록을 만들거나 수정했는지 오늘 탭 협업 패널에서 요약할 때 사용됩니다.
  Future<List<JsonMap>> activity(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/activity?pageSize=30');
    return data;
  }

  // 생성된 병원 리포트 이력을 조회합니다.
  // 최근 리포트 아래에 과거 문서를 간단히 보여주기 위해 작은 페이지 크기로 가져옵니다.
  Future<List<JsonMap>> visitReports(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/visit-reports?pageSize=20');
    return data;
  }

  // 반려견의 질환 목록을 조회합니다.
  // 민감 기록 필터링은 서버 응답에 이미 반영되며, 앱은 내려온 collaboration 메타만 표시합니다.
  Future<List<JsonMap>> conditions(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/conditions',
    );
    return data.cast<JsonMap>();
  }

  // 반려견의 복약 목록을 조회합니다.
  // 활성 여부와 처방 정보를 함께 받아 건강 탭과 병원 리포트 질문 목록에 반영합니다.
  Future<List<JsonMap>> medications(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/medications',
    );
    return data.cast<JsonMap>();
  }

  // 질환과 복약 관리 API입니다.
  // 장기 건강 정보는 비용 예측과 방문 리포트에 영향을 주므로 생성, 수정, 삭제가 모두 서버 계산으로 이어집니다.
  // 새 질환 기록을 생성합니다.
  // 민감 기록 여부를 함께 보내 viewer 권한 사용자가 볼 수 있는 범위를 서버에서 제한하게 합니다.
  Future<JsonMap> createCondition({
    required int dogId,
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
    bool isSensitive = false,
  }) {
    return _request<JsonMap>(
      'POST',
      '/dogs/$dogId/conditions',
      body: {
        'conditionType': conditionType,
        'conditionName': conditionName,
        'severity': severity,
        'diagnosedOn': diagnosedOn.trim().isEmpty ? null : diagnosedOn,
        'status': status,
        'notes': notes,
        'isSensitive': isSensitive,
      },
    );
  }

  // 기존 질환 기록의 상태, 심각도, 메모, 민감 여부를 수정합니다.
  // isSensitive가 null이면 기존 민감 설정을 유지해 단순 텍스트 수정으로 권한 상태가 바뀌지 않게 합니다.
  Future<JsonMap> updateCondition({
    required int conditionId,
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
    bool? isSensitive,
  }) {
    final body = <String, dynamic>{
      'conditionType': conditionType,
      'conditionName': conditionName,
      'severity': severity,
      'diagnosedOn': diagnosedOn.trim().isEmpty ? null : diagnosedOn,
      'status': status,
      'notes': notes,
    };
    if (isSensitive != null) {
      body['isSensitive'] = isSensitive;
    }
    return _request<JsonMap>('PATCH', '/conditions/$conditionId', body: body);
  }

  // 질환 기록을 삭제합니다.
  // 서버가 삭제 권한과 감사 로그 생성을 처리하므로 화면은 성공 후 목록만 다시 불러옵니다.
  Future<JsonMap> deleteCondition(int conditionId) {
    return _request<JsonMap>('DELETE', '/conditions/$conditionId');
  }

  // 새 복약 정보를 생성합니다.
  // 시작일, 종료일, 처방자, 복용 주기 텍스트를 함께 보내 병원 리포트의 현재 복약 요약에 활용합니다.
  Future<JsonMap> createMedication({
    required int dogId,
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
    bool isSensitive = false,
  }) {
    return _request<JsonMap>(
      'POST',
      '/dogs/$dogId/medications',
      body: {
        'medicationName': medicationName,
        'dosage': dosage,
        'frequencyText': frequencyText,
        'startedOn': startedOn.trim().isEmpty ? null : startedOn,
        'endedOn': endedOn.trim().isEmpty ? null : endedOn,
        'prescribedBy': prescribedBy,
        'isActive': isActive,
        'notes': notes,
        'isSensitive': isSensitive,
      },
    );
  }

  // 기존 복약 기록을 수정합니다.
  // 활성 여부와 종료일을 함께 다뤄 복약 중단 기록도 동일한 화면에서 관리할 수 있게 합니다.
  Future<JsonMap> updateMedication({
    required int medicationId,
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
    bool? isSensitive,
  }) {
    final body = <String, dynamic>{
      'medicationName': medicationName,
      'dosage': dosage,
      'frequencyText': frequencyText,
      'startedOn': startedOn.trim().isEmpty ? null : startedOn,
      'endedOn': endedOn.trim().isEmpty ? null : endedOn,
      'prescribedBy': prescribedBy,
      'isActive': isActive,
      'notes': notes,
    };
    if (isSensitive != null) {
      body['isSensitive'] = isSensitive;
    }
    return _request<JsonMap>('PATCH', '/medications/$medicationId', body: body);
  }

  // 복약 기록을 삭제합니다.
  // 삭제된 항목은 건강 탭, 리포트 입력 데이터, 협업 활동 목록에서 다음 새로고침 때 사라집니다.
  Future<JsonMap> deleteMedication(int medicationId) {
    return _request<JsonMap>('DELETE', '/medications/$medicationId');
  }

  // 돌봄 일정 API입니다.
  // 완료와 건너뛰기는 반복 일정 생성까지 서버가 처리하므로 앱은 응답을 받아 목록만 새로고침하면 됩니다.
  // 케어 일정을 완료 처리합니다.
  // 반복 주기가 있는 일정이면 서버가 다음 회차를 생성하므로 앱은 완료 결과 후 목록을 갱신합니다.
  Future<JsonMap> completeSchedule(int scheduleId) {
    return _request<JsonMap>('POST', '/care-schedules/$scheduleId/complete');
  }

  // 새 케어 일정을 생성합니다.
  // 반복 주기와 담당자가 선택된 경우에만 payload에 포함해 서버의 기본값 계산을 방해하지 않습니다.
  Future<JsonMap> createCareSchedule({
    required int dogId,
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    int? repeatCycleDays,
    int? assignedToUserId,
  }) {
    final body = <String, dynamic>{
      'scheduleType': scheduleType,
      'title': title,
      'dueDate': dueDate,
      'description': description,
      'priority': priority,
    };
    if (repeatCycleDays != null) {
      body['repeatCycleDays'] = repeatCycleDays;
    }
    if (assignedToUserId != null) {
      body['assignedToUserId'] = assignedToUserId;
    }

    return _request<JsonMap>('POST', '/dogs/$dogId/care-schedules', body: body);
  }

  // 기존 케어 일정의 날짜, 우선순위, 반복, 담당자, 알림 설정을 수정합니다.
  // repeatCycleDays는 null도 의미가 있으므로 본문에 포함해 반복 해제를 명시할 수 있게 합니다.
  Future<JsonMap> updateCareSchedule({
    required int scheduleId,
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    required bool reminderEnabled,
    int? repeatCycleDays,
    int? assignedToUserId,
  }) {
    final body = <String, dynamic>{
      'scheduleType': scheduleType,
      'title': title,
      'dueDate': dueDate,
      'description': description,
      'priority': priority,
      'reminderEnabled': reminderEnabled,
      'repeatCycleDays': repeatCycleDays,
    };
    if (assignedToUserId != null) {
      body['assignedToUserId'] = assignedToUserId;
    }
    return _request<JsonMap>(
      'PATCH',
      '/care-schedules/$scheduleId',
      body: body,
    );
  }

  // 케어 일정을 삭제합니다.
  // 서버가 권한 확인과 감사 로그 기록을 처리하므로 앱은 성공 후 목록만 다시 갱신합니다.
  Future<JsonMap> deleteCareSchedule(int scheduleId) {
    return _request<JsonMap>('DELETE', '/care-schedules/$scheduleId');
  }

  // 케어 일정을 오늘 목록에서 건너뛰기 처리합니다.
  // 완료와 달리 수행 기록을 남기지 않고 다음 반복 또는 목록 갱신만 서버 규칙에 맡깁니다.
  Future<JsonMap> skipSchedule(int scheduleId) {
    return _request<JsonMap>('POST', '/care-schedules/$scheduleId/skip');
  }

  // 선택한 반려견의 최신 비용 예측 결과를 조회합니다.
  // 아직 예측이 없을 때는 서버 응답 정책에 따라 빈 상태나 오류가 내려오며 화면이 이를 처리합니다.
  Future<JsonMap> latestForecast(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/cost-forecasts/latest');
  }

  // 비용 예측 API입니다.
  // 최신 예측, 이력, 수동 재계산을 분리해 화면이 읽기와 쓰기 행동을 명확하게 다루게 합니다.
  // 비용 예측 이력을 조회합니다.
  // 현재 화면은 일부만 보여주지만, 추세 비교나 예측 편향 분석을 확장할 때 그대로 재사용할 수 있습니다.
  Future<List<JsonMap>> forecastHistory(int dogId) async {
    final data = await _pagedList(
      '/dogs/$dogId/cost-forecasts/history?pageSize=30',
    );
    return data;
  }

  // 서버에 최신 원천 기록을 기준으로 비용 예측을 다시 계산하도록 요청합니다.
  // 계산 결과는 즉시 반환되어 리포트 탭의 수치와 인사이트를 갱신하는 데 사용됩니다.
  Future<JsonMap> recalculateForecast(int dogId) {
    return _request<JsonMap>('POST', '/dogs/$dogId/cost-forecasts/recalculate');
  }

  // 건강 로그, 비용, 병원 방문 기록 API입니다.
  // 각각 민감 기록 여부를 함께 보낼 수 있어 가족 역할에 따른 노출 정책이 서버에서 적용됩니다.
  // 새 건강 로그를 생성합니다.
  // 값, 단위, 메타데이터는 선택 항목이라 입력된 값만 서버로 보내 빈 필드가 의미 없는 데이터로 저장되지 않게 합니다.
  Future<JsonMap> createHealthLog({
    required int dogId,
    required String logType,
    required String title,
    String? memo,
    String? recordedAt,
    num? valueNumeric,
    String? valueUnit,
    JsonMap? metadata,
    bool isSensitive = false,
  }) {
    final body = <String, dynamic>{'logType': logType, 'title': title};
    if (memo != null && memo.trim().isNotEmpty) {
      body['memo'] = memo;
    }
    if (recordedAt != null && recordedAt.trim().isNotEmpty) {
      body['recordedAt'] = recordedAt;
    }
    if (valueNumeric != null) {
      body['valueNumeric'] = valueNumeric;
    }
    if (valueUnit != null && valueUnit.trim().isNotEmpty) {
      body['valueUnit'] = valueUnit;
    }
    if (metadata != null && metadata.isNotEmpty) {
      body['metadata'] = metadata;
    }
    body['isSensitive'] = isSensitive;

    return _request<JsonMap>('POST', '/dogs/$dogId/health-logs', body: body);
  }

  // 기존 건강 로그를 수정합니다.
  // recordedAt과 valueUnit처럼 빈 문자열과 null의 의미가 다른 필드는 본문 구성 단계에서 분리해 보냅니다.
  Future<JsonMap> updateHealthLog({
    required int logId,
    required String logType,
    required String title,
    required String memo,
    String? recordedAt,
    num? valueNumeric,
    String? valueUnit,
    JsonMap? metadata,
    bool? isSensitive,
  }) {
    final body = <String, dynamic>{
      'logType': logType,
      'title': title,
      'memo': memo,
    };
    if (recordedAt != null && recordedAt.trim().isNotEmpty) {
      body['recordedAt'] = recordedAt;
    }
    if (valueNumeric != null) {
      body['valueNumeric'] = valueNumeric;
    }
    if (valueUnit?.trim().isNotEmpty ?? false) {
      body['valueUnit'] = valueUnit;
    }
    if (metadata != null) {
      body['metadata'] = metadata;
    }
    if (isSensitive != null) {
      body['isSensitive'] = isSensitive;
    }

    return _request<JsonMap>('PATCH', '/health-logs/$logId', body: body);
  }

  // 건강 로그를 삭제합니다.
  // 삭제 후 기록 탭과 예측/리포트 입력 데이터가 같은 상태가 되도록 상위 화면에서 전체 데이터를 다시 읽습니다.
  Future<JsonMap> deleteHealthLog(int logId) {
    return _request<JsonMap>('DELETE', '/health-logs/$logId');
  }

  // 새 지출 기록을 생성합니다.
  // 금액과 카테고리는 필수이고, 거래처/메모/날짜는 입력된 경우에만 포함해 간단 입력 흐름을 유지합니다.
  Future<JsonMap> createExpense({
    required int dogId,
    required String category,
    required num amount,
    String? expenseDate,
    String? vendorName,
    String? memo,
    bool isSensitive = false,
  }) {
    return _request<JsonMap>(
      'POST',
      '/dogs/$dogId/expenses',
      body: {
        'expenseCategory': category,
        'amount': amount,
        if (expenseDate != null && expenseDate.trim().isNotEmpty)
          'expenseDate': expenseDate,
        if (vendorName != null && vendorName.trim().isNotEmpty)
          'vendorName': vendorName,
        if (memo != null && memo.trim().isNotEmpty) 'memo': memo,
        'isSensitive': isSensitive,
      },
    );
  }

  // 기존 지출 기록을 수정합니다.
  // 민감 여부가 전달된 경우에만 변경해, 금액 수정 중 권한 플래그가 의도치 않게 초기화되지 않도록 합니다.
  Future<JsonMap> updateExpense({
    required int expenseId,
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool? isSensitive,
  }) {
    final body = <String, dynamic>{
      'expenseCategory': category,
      'amount': amount,
      if (expenseDate.trim().isNotEmpty) 'expenseDate': expenseDate,
      'vendorName': vendorName,
      'memo': memo,
    };
    if (isSensitive != null) {
      body['isSensitive'] = isSensitive;
    }
    return _request<JsonMap>('PATCH', '/expenses/$expenseId', body: body);
  }

  // 지출 기록을 삭제합니다.
  // 비용 예측은 지출 이력을 보정값으로 쓰기 때문에 삭제 후 재계산하면 결과가 달라질 수 있습니다.
  Future<JsonMap> deleteExpense(int expenseId) {
    return _request<JsonMap>('DELETE', '/expenses/$expenseId');
  }

  // 새 병원 방문 기록을 생성합니다.
  // 진료비가 함께 입력되면 서버에 연결 지출 생성을 요청해 방문 기록과 비용 기록을 한 흐름으로 묶습니다.
  Future<JsonMap> createMedicalVisit({
    required int dogId,
    required String hospitalName,
    String? veterinarianName,
    String? visitDate,
    required String visitReason,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required String prescribedItems,
    required String followUpDate,
    String? notes,
    required num? expenseAmount,
    String? expenseDate,
    String? expenseMemo,
    bool isSensitive = false,
  }) {
    return _request<JsonMap>(
      'POST',
      '/dogs/$dogId/medical-visits',
      body: {
        'hospitalName': hospitalName,
        if (veterinarianName != null && veterinarianName.trim().isNotEmpty)
          'veterinarianName': veterinarianName,
        if (visitDate != null && visitDate.trim().isNotEmpty)
          'visitDate': visitDate,
        if (visitReason.trim().isNotEmpty) 'visitReason': visitReason,
        if (symptoms.trim().isNotEmpty) 'symptoms': symptoms,
        if (diagnosis.trim().isNotEmpty) 'diagnosis': diagnosis,
        if (treatment.trim().isNotEmpty) 'treatment': treatment,
        if (prescribedItems.trim().isNotEmpty)
          'prescribedItems': prescribedItems,
        if (followUpDate.trim().isNotEmpty) 'followUpDate': followUpDate,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes,
        'isSensitive': isSensitive,
        if (expenseAmount != null && expenseAmount > 0)
          'expense': {
            'create': true,
            'amount': expenseAmount,
            if (expenseDate != null && expenseDate.trim().isNotEmpty)
              'expenseDate': expenseDate,
            'vendorName': hospitalName,
            if (expenseMemo != null && expenseMemo.trim().isNotEmpty)
              'memo': expenseMemo,
          },
      },
    );
  }

  // 기존 병원 방문 기록을 수정합니다.
  // 첨부파일과 연결 지출은 별도 API가 담당하므로 이 메서드는 방문 본문 필드만 갱신합니다.
  Future<JsonMap> updateMedicalVisit({
    required int visitId,
    required String hospitalName,
    String? veterinarianName,
    String? visitDate,
    required String visitReason,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required String prescribedItems,
    required String followUpDate,
    required String notes,
    bool? isSensitive,
  }) {
    final body = <String, dynamic>{
      'hospitalName': hospitalName,
      if (veterinarianName != null && veterinarianName.trim().isNotEmpty)
        'veterinarianName': veterinarianName,
      if (visitDate != null && visitDate.trim().isNotEmpty)
        'visitDate': visitDate,
      'visitReason': visitReason,
      'symptoms': symptoms,
      'diagnosis': diagnosis,
      'treatment': treatment,
      'prescribedItems': prescribedItems,
      if (followUpDate.trim().isNotEmpty) 'followUpDate': followUpDate,
      'notes': notes,
    };
    if (isSensitive != null) {
      body['isSensitive'] = isSensitive;
    }
    return _request<JsonMap>('PATCH', '/medical-visits/$visitId', body: body);
  }

  // 병원 방문 기록을 삭제합니다.
  // 서버가 연결 첨부파일 정리와 권한 검사를 처리하며, 앱은 성공 후 방문 목록을 갱신합니다.
  Future<JsonMap> deleteMedicalVisit(int visitId) {
    return _request<JsonMap>('DELETE', '/medical-visits/$visitId');
  }

  // 병원 방문 첨부 파일 API입니다.
  // 파일 업로드와 다운로드는 일반 JSON 요청과 달리 multipart와 raw bytes를 직접 다룹니다.
  // 병원 방문에 첨부파일을 업로드합니다.
  // Multipart 요청은 일반 JSON _request와 구조가 달라 토큰 헤더와 응답 해석을 직접 조립합니다.
  Future<JsonMap> uploadVisitAttachment({
    required int visitId,
    required String fileType,
    required String filename,
    required Uint8List bytes,
  }) async {
    final uri = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/$'), '')}/medical-visits/$visitId/attachments',
    );
    final request = http.MultipartRequest('POST', uri)
      ..headers.addAll({
        'Accept': 'application/json',
        if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
      })
      ..fields['fileType'] = fileType
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: filename),
      );

    try {
      final streamed = await _http.send(request);
      final response = await http.Response.fromStream(streamed);
      return _decodeResponse<JsonMap>(response);
    } on http.ClientException {
      throw ApiException(
        'API 서버 연결에 실패했습니다. 백엔드 서버와 API 주소를 확인하세요. ($baseUrl)',
        code: 'NETWORK_ERROR',
      );
    }
  }

  // 첨부파일 본문을 바이트 배열로 다운로드합니다.
  // 이미지 미리보기나 공유 기능이 JSON이 아닌 원본 파일 데이터를 필요로 할 때 사용합니다.
  Future<Uint8List> downloadAttachment(int attachmentId) async {
    final uri = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/$'), '')}/attachments/$attachmentId/download',
    );
    try {
      final response = await _http.get(
        uri,
        headers: {
          if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
        },
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          '첨부파일 다운로드에 실패했습니다.',
          statusCode: response.statusCode,
        );
      }
      return response.bodyBytes;
    } on http.ClientException {
      throw ApiException(
        'API 서버 연결에 실패했습니다. 백엔드 서버와 API 주소를 확인하세요. ($baseUrl)',
        code: 'NETWORK_ERROR',
      );
    }
  }

  // 병원 방문 첨부파일을 삭제합니다.
  // 서버가 실제 파일과 DB 레코드를 함께 정리하므로 앱은 결과를 받은 뒤 첨부 목록만 다시 읽으면 됩니다.
  Future<JsonMap> deleteAttachment(int attachmentId) {
    return _request<JsonMap>('DELETE', '/attachments/$attachmentId');
  }

  // 방문 리포트 API입니다.
  // 서버가 현재 기록을 바탕으로 리포트를 생성하고, 앱은 최신 리포트나 이력 목록을 표시합니다.
  // 현재 반려견 기록을 기준으로 새 병원 방문 리포트를 생성합니다.
  // 생성 결과는 최신 리포트 카드와 과거 리포트 목록 양쪽에 반영됩니다.
  Future<JsonMap> generateVisitReport(int dogId) {
    return _request<JsonMap>('POST', '/dogs/$dogId/visit-reports');
  }

  // 선택한 반려견의 최신 병원 리포트 하나를 조회합니다.
  // 리포트가 아직 없을 수 있으므로 null을 허용해 빈 상태 화면을 자연스럽게 표시합니다.
  Future<JsonMap?> latestVisitReport(int dogId) {
    return _request<JsonMap?>('GET', '/dogs/$dogId/visit-reports/latest');
  }

  // 서버의 페이지 응답에서 items 배열만 꺼내는 내부 헬퍼입니다.
  // 화면 코드는 페이지 메타데이터가 필요 없는 기본 목록에서는 List<JsonMap>만 받도록 단순화됩니다.
  Future<List<JsonMap>> _pagedList(String path) async {
    final data = await _request<JsonMap>('GET', path);
    return (data['items'] as List<dynamic>? ?? []).cast<JsonMap>();
  }

  // 모든 JSON 기반 API 요청이 통과하는 공통 HTTP 실행 함수입니다.
  // 인증 헤더, JSON 인코딩, 상태 코드 검사, 에러 응답 파싱을 한곳에서 처리합니다.
  Future<T> _request<T>(String method, String path, {JsonMap? body}) async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
    };

    late http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await _http.get(uri, headers: headers);
        case 'POST':
          response = await _http.post(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        case 'PATCH':
          response = await _http.patch(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        case 'DELETE':
          response = await _http.delete(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        default:
          throw ArgumentError('Unsupported method: $method');
      }
    } on http.ClientException {
      throw ApiException(
        'API 서버 연결에 실패했습니다. 백엔드 서버와 API 주소를 확인하세요. ($baseUrl)',
        code: 'NETWORK_ERROR',
      );
    }

    return _decodeResponse<T>(response);
  }

  // 서버의 표준 응답 래퍼를 실제 데이터 타입으로 풀어냅니다.
  // HTTP 오류, JSON 파싱 실패, success=false 응답을 모두 ApiException으로 통일해 화면 오류 처리 방식을 단순하게 합니다.
  T _decodeResponse<T>(http.Response response) {
    late JsonMap decoded;
    try {
      decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as JsonMap;
    } on FormatException {
      throw ApiException(
        'API 응답을 해석할 수 없습니다.',
        code: 'INVALID_RESPONSE',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded['error'] as JsonMap?;
      throw ApiException(
        error?['message'] as String? ?? 'API request failed',
        code: error?['code'] as String?,
        statusCode: response.statusCode,
      );
    }

    if (decoded['success'] != true) {
      throw ApiException(
        'Unexpected API response',
        statusCode: response.statusCode,
      );
    }

    return decoded['data'] as T;
  }
}

// 실행 환경에 따라 기본 API 주소를 고릅니다.
// 웹 개발 서버에서는 localhost를 쓰고, Android 에뮬레이터에서는 호스트 머신을 가리키는 10.0.2.2를 사용합니다.
String resolveDefaultApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL');
  if (configured.isNotEmpty) {
    return configured;
  }

  final hostRunsOnDeveloperMachine =
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  return hostRunsOnDeveloperMachine
      ? 'http://localhost:4000/api/v1'
      : 'http://10.0.2.2:4000/api/v1';
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

typedef JsonMap = Map<String, dynamic>;

/// API 호출 실패 시 화면에 표시할 메시지와 서버 오류 코드를 함께 전달하는 예외입니다.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.statusCode});

  final String message;
  final String? code;
  final int? statusCode;

  /// 예외 객체가 스낵바나 로그에 바로 표시될 때 메시지만 보이도록 변환합니다.
  @override
  String toString() => message;
}

/// Flutter 화면이 백엔드 REST API와 통신할 때 사용하는 단일 HTTP 클라이언트입니다.
class ApiClient {
  ApiClient({String? baseUrl, http.Client? httpClient})
    : baseUrl = baseUrl ?? resolveDefaultApiBaseUrl(),
      _http = httpClient ?? http.Client();

  final String baseUrl;
  final http.Client _http;
  String? _accessToken;

  /// 액세스 토큰 보유 여부로 현재 세션이 인증 상태인지 알려줍니다.
  bool get isAuthenticated => _accessToken != null;

  /// 인증 요청 헤더에 넣을 현재 액세스 토큰을 노출합니다.
  String? get accessToken => _accessToken;

  /// 로그인이나 저장된 세션 복원 후 사용할 액세스 토큰을 메모리에 저장합니다.
  void setSessionToken(String? token) {
    _accessToken = token;
  }

  /// 로그아웃 또는 인증 만료 시 메모리에 남은 액세스 토큰을 제거합니다.
  void clearSession() {
    _accessToken = null;
  }

  /// 이메일, 비밀번호, 이름으로 신규 계정을 생성합니다.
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

  /// 로그인 성공 응답에서 액세스 토큰을 꺼내 이후 요청에 재사용합니다.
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

  /// 현재 사용자에게 보이는 반려견 목록을 조회합니다.
  Future<List<JsonMap>> dogs() async {
    final data = await _request<List<dynamic>>('GET', '/dogs');
    return data.cast<JsonMap>();
  }

  /// 현재 액세스 토큰에 해당하는 사용자 프로필을 조회합니다.
  Future<JsonMap> me() {
    return _request<JsonMap>('GET', '/auth/me');
  }

  /// 온보딩 폼에서 입력한 반려견 정보를 서버에 등록합니다.
  Future<JsonMap> onboardDog(JsonMap payload) {
    return _request<JsonMap>('POST', '/onboarding/dogs', body: payload);
  }

  /// 반려견 기본 프로필과 사진 URL 등 수정 가능한 필드를 갱신합니다.
  Future<JsonMap> updateDog({required int dogId, required JsonMap payload}) {
    return _request<JsonMap>('PATCH', '/dogs/$dogId', body: payload);
  }

  /// 반려견 삭제 전 함께 제거될 관련 기록 요약을 조회합니다.
  Future<JsonMap> dogDeletePreview(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/delete-preview');
  }

  /// 반려견과 연결된 케어 기록을 서버에서 삭제합니다.
  Future<JsonMap> deleteDog(int dogId) {
    return _request<JsonMap>('DELETE', '/dogs/$dogId');
  }

  /// 반려견을 함께 관리하는 가족 구성원 목록을 조회합니다.
  Future<List<JsonMap>> dogMembers(int dogId) async {
    final data = await _request<List<dynamic>>('GET', '/dogs/$dogId/members');
    return data.cast<JsonMap>();
  }

  /// 이메일과 권한 역할로 반려견 공동 관리자를 초대합니다.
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

  /// 반려견 멤버십의 viewer/editor/owner 역할을 변경합니다.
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

  /// 반려견 공동 관리 멤버를 제거합니다.
  Future<JsonMap> removeDogMembership(int membershipId) {
    return _request<JsonMap>('DELETE', '/dog-memberships/$membershipId');
  }

  /// 오늘 탭에 필요한 반려견 대시보드 요약을 조회합니다.
  Future<JsonMap> dashboard(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/dashboard');
  }

  /// 반려견의 미완료 케어 일정 목록을 조회합니다.
  Future<List<JsonMap>> careSchedules(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/care-schedules?status=pending',
    );
    return data.cast<JsonMap>();
  }

  /// 반려견 건강 로그를 페이지네이션 API로 모아 가져옵니다.
  Future<List<JsonMap>> healthLogs(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/health-logs?pageSize=50');
    return data;
  }

  /// 반려견 병원 방문 기록을 최신순으로 조회합니다.
  Future<List<JsonMap>> medicalVisits(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/medical-visits?pageSize=50');
    return data;
  }

  /// 병원 방문 기록에 연결된 영수증이나 파일 첨부 목록을 가져옵니다.
  Future<List<JsonMap>> visitAttachments(int visitId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/medical-visits/$visitId/attachments',
    );
    return data.cast<JsonMap>();
  }

  /// 반려견 지출 내역을 페이지네이션으로 조회합니다.
  Future<List<JsonMap>> expenses(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/expenses?pageSize=50');
    return data;
  }

  /// 반려견 기록 탭의 통합 타임라인 데이터를 조회합니다.
  Future<List<JsonMap>> timeline(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/timeline?pageSize=60');
    return data;
  }

  /// 공동 관리자가 남긴 최근 변경 활동을 조회합니다.
  Future<List<JsonMap>> activity(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/activity?pageSize=30');
    return data;
  }

  /// 반려견 병원 방문 리포트 생성 이력을 조회합니다.
  Future<List<JsonMap>> visitReports(int dogId) async {
    final data = await _pagedList('/dogs/$dogId/visit-reports?pageSize=20');
    return data;
  }

  /// 반려견의 질환과 건강 상태 목록을 가져옵니다.
  Future<List<JsonMap>> conditions(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/conditions',
    );
    return data.cast<JsonMap>();
  }

  /// 반려견의 복약 기록 목록을 가져옵니다.
  Future<List<JsonMap>> medications(int dogId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/dogs/$dogId/medications',
    );
    return data.cast<JsonMap>();
  }

  /// 반려견 질환 정보를 새로 등록하고 민감 기록 여부를 함께 전달합니다.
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

  /// 반려견 질환의 유형, 심각도, 상태와 민감 설정을 수정합니다.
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

  /// 반려견 질환 기록을 삭제합니다.
  Future<JsonMap> deleteCondition(int conditionId) {
    return _request<JsonMap>('DELETE', '/conditions/$conditionId');
  }

  /// 반려견 복약 이름, 용량, 주기와 처방 정보를 새로 저장합니다.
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

  /// 반려견 복약 기록의 활성 여부와 상세 정보를 수정합니다.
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

  /// 반려견 복약 기록을 삭제합니다.
  Future<JsonMap> deleteMedication(int medicationId) {
    return _request<JsonMap>('DELETE', '/medications/$medicationId');
  }

  /// 반려견 케어 일정을 완료 처리하고 반복 일정이 있으면 서버에서 다음 회차를 만듭니다.
  Future<JsonMap> completeSchedule(int scheduleId) {
    return _request<JsonMap>('POST', '/care-schedules/$scheduleId/complete');
  }

  /// 반려견 케어 일정을 생성하며 반복 주기와 담당자 정보를 함께 보냅니다.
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

  /// 반려견 케어 일정의 날짜, 우선순위, 알림, 담당자를 수정합니다.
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

  /// 반려견 케어 일정을 삭제합니다.
  Future<JsonMap> deleteCareSchedule(int scheduleId) {
    return _request<JsonMap>('DELETE', '/care-schedules/$scheduleId');
  }

  /// 반려견 케어 일정을 건너뜀 처리합니다.
  Future<JsonMap> skipSchedule(int scheduleId) {
    return _request<JsonMap>('POST', '/care-schedules/$scheduleId/skip');
  }

  /// 반려견의 최신 월간 비용 예측 결과를 조회합니다.
  Future<JsonMap> latestForecast(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/cost-forecasts/latest');
  }

  /// 반려견 비용 예측 결과의 최근 이력을 조회합니다.
  Future<List<JsonMap>> forecastHistory(int dogId) async {
    final data = await _pagedList(
      '/dogs/$dogId/cost-forecasts/history?pageSize=30',
    );
    return data;
  }

  /// 반려견 기록을 바탕으로 비용 예측을 다시 계산하도록 요청합니다.
  Future<JsonMap> recalculateForecast(int dogId) {
    return _request<JsonMap>('POST', '/dogs/$dogId/cost-forecasts/recalculate');
  }

  /// 반려견 체중, 증상, 배변 등 건강 로그를 새로 저장합니다.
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

  /// 반려견 건강 로그의 측정값, 메모, 민감 여부를 수정합니다.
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

  /// 반려견 건강 로그를 삭제합니다.
  Future<JsonMap> deleteHealthLog(int logId) {
    return _request<JsonMap>('DELETE', '/health-logs/$logId');
  }

  /// 반려견 지출 내역을 생성하고 비용 예측 근거로 활용될 정보를 보냅니다.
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

  /// 반려견 지출 내역의 금액, 날짜, 카테고리, 민감 여부를 수정합니다.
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

  /// 반려견 지출 내역을 삭제합니다.
  Future<JsonMap> deleteExpense(int expenseId) {
    return _request<JsonMap>('DELETE', '/expenses/$expenseId');
  }

  /// 반려견 병원 방문 기록과 선택적인 연결 지출을 함께 생성합니다.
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

  /// 반려견 병원 방문 기록과 연결 비용 정보를 수정합니다.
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

  /// 반려견 병원 방문 기록을 삭제합니다.
  Future<JsonMap> deleteMedicalVisit(int visitId) {
    return _request<JsonMap>('DELETE', '/medical-visits/$visitId');
  }

  /// 반려견 병원 방문 기록에 영수증 또는 문서 파일을 업로드합니다.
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

  /// 반려견 방문 첨부 파일을 바이너리 데이터로 내려받습니다.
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

  /// 반려견 방문 첨부 파일을 서버와 저장소에서 삭제합니다.
  Future<JsonMap> deleteAttachment(int attachmentId) {
    return _request<JsonMap>('DELETE', '/attachments/$attachmentId');
  }

  /// 반려견의 최근 건강 기록을 요약한 병원 방문 리포트를 생성합니다.
  Future<JsonMap> generateVisitReport(int dogId) {
    return _request<JsonMap>('POST', '/dogs/$dogId/visit-reports');
  }

  /// 반려견의 최신 병원 방문 리포트가 있으면 가져오고 없으면 null을 반환합니다.
  Future<JsonMap?> latestVisitReport(int dogId) {
    return _request<JsonMap?>('GET', '/dogs/$dogId/visit-reports/latest');
  }

  // ── Cat API methods ──────────────────────────────────────────────────────

  Future<List<JsonMap>> cats() async {
    final data = await _request<List<dynamic>>('GET', '/cats');
    return data.cast<JsonMap>();
  }

  /// 온보딩 폼에서 입력한 고양이 정보를 서버에 등록합니다.
  Future<JsonMap> onboardCat(JsonMap payload) {
    return _request<JsonMap>('POST', '/onboarding/cats', body: payload);
  }

  /// 고양이 기본 프로필과 사진 URL 등 수정 가능한 필드를 갱신합니다.
  Future<JsonMap> updateCat({required int catId, required JsonMap payload}) {
    return _request<JsonMap>('PATCH', '/cats/$catId', body: payload);
  }

  /// 고양이 삭제 전 함께 제거될 관련 기록 요약을 조회합니다.
  Future<JsonMap> catDeletePreview(int catId) {
    return _request<JsonMap>('GET', '/cats/$catId/delete-preview');
  }

  /// 고양이와 연결된 케어 기록을 서버에서 삭제합니다.
  Future<JsonMap> deleteCat(int catId) {
    return _request<JsonMap>('DELETE', '/cats/$catId');
  }

  /// 고양이를 함께 관리하는 가족 구성원 목록을 조회합니다.
  Future<List<JsonMap>> catMembers(int catId) async {
    final data = await _request<List<dynamic>>('GET', '/cats/$catId/members');
    return data.cast<JsonMap>();
  }

  /// 이메일과 권한 역할로 고양이 공동 관리자를 초대합니다.
  Future<JsonMap> addCatMember({
    required int catId,
    required String email,
    required String role,
  }) {
    return _request<JsonMap>(
      'POST',
      '/cats/$catId/members',
      body: {'email': email, 'role': role},
    );
  }

  /// 고양이 멤버십의 viewer/editor/owner 역할을 변경합니다.
  Future<JsonMap> updateCatMembership({
    required int membershipId,
    required String role,
  }) {
    return _request<JsonMap>(
      'PATCH',
      '/cat-memberships/$membershipId',
      body: {'role': role},
    );
  }

  /// 고양이 공동 관리 멤버를 제거합니다.
  Future<JsonMap> removeCatMembership(int membershipId) {
    return _request<JsonMap>('DELETE', '/cat-memberships/$membershipId');
  }

  /// 오늘 탭에 필요한 고양이 대시보드 요약을 조회합니다.
  Future<JsonMap> catDashboard(int catId) {
    return _request<JsonMap>('GET', '/cats/$catId/dashboard');
  }

  /// 고양이의 미완료 케어 일정 목록을 조회합니다.
  Future<List<JsonMap>> catCareSchedules(int catId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/cats/$catId/care-schedules?status=pending',
    );
    return data.cast<JsonMap>();
  }

  /// 고양이 케어 일정을 생성하며 반복 주기와 담당자 정보를 함께 보냅니다.
  Future<JsonMap> createCatCareSchedule({
    required int catId,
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
    if (repeatCycleDays != null) body['repeatCycleDays'] = repeatCycleDays;
    if (assignedToUserId != null) body['assignedToUserId'] = assignedToUserId;
    return _request<JsonMap>('POST', '/cats/$catId/care-schedules', body: body);
  }

  /// 고양이 케어 일정의 날짜, 우선순위, 알림, 담당자를 수정합니다.
  Future<JsonMap> updateCatCareSchedule({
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
    if (assignedToUserId != null) body['assignedToUserId'] = assignedToUserId;
    return _request<JsonMap>(
      'PATCH',
      '/cat-care-schedules/$scheduleId',
      body: body,
    );
  }

  /// 고양이 케어 일정을 삭제합니다.
  Future<JsonMap> deleteCatCareSchedule(int scheduleId) {
    return _request<JsonMap>('DELETE', '/cat-care-schedules/$scheduleId');
  }

  /// 고양이 케어 일정을 완료 처리하고 반복 일정이 있으면 서버에서 다음 회차를 만듭니다.
  Future<JsonMap> completeCatSchedule(int scheduleId) {
    return _request<JsonMap>(
      'POST',
      '/cat-care-schedules/$scheduleId/complete',
    );
  }

  /// 고양이 케어 일정을 건너뜀 처리합니다.
  Future<JsonMap> skipCatSchedule(int scheduleId) {
    return _request<JsonMap>('POST', '/cat-care-schedules/$scheduleId/skip');
  }

  /// 고양이 건강 로그를 조회합니다.
  Future<List<JsonMap>> catHealthLogs(int catId) async {
    return _pagedList('/cats/$catId/health-logs?pageSize=50');
  }

  /// 고양이 체중, 증상, 배변 등 건강 로그를 새로 저장합니다.
  Future<JsonMap> createCatHealthLog({
    required int catId,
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
    if (memo != null && memo.trim().isNotEmpty) body['memo'] = memo;
    if (recordedAt != null && recordedAt.trim().isNotEmpty) {
      body['recordedAt'] = recordedAt;
    }
    if (valueNumeric != null) body['valueNumeric'] = valueNumeric;
    if (valueUnit != null && valueUnit.trim().isNotEmpty) {
      body['valueUnit'] = valueUnit;
    }
    if (metadata != null && metadata.isNotEmpty) body['metadata'] = metadata;
    body['isSensitive'] = isSensitive;
    return _request<JsonMap>('POST', '/cats/$catId/health-logs', body: body);
  }

  /// 고양이 건강 로그의 측정값, 메모, 민감 여부를 수정합니다.
  Future<JsonMap> updateCatHealthLog({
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
    if (valueNumeric != null) body['valueNumeric'] = valueNumeric;
    if (valueUnit?.trim().isNotEmpty ?? false) body['valueUnit'] = valueUnit;
    if (metadata != null) body['metadata'] = metadata;
    if (isSensitive != null) body['isSensitive'] = isSensitive;
    return _request<JsonMap>('PATCH', '/cat-health-logs/$logId', body: body);
  }

  /// 고양이 건강 로그를 삭제합니다.
  Future<JsonMap> deleteCatHealthLog(int logId) {
    return _request<JsonMap>('DELETE', '/cat-health-logs/$logId');
  }

  /// 고양이 병원 방문 기록을 최신순으로 조회합니다.
  Future<List<JsonMap>> catMedicalVisits(int catId) async {
    return _pagedList('/cats/$catId/medical-visits?pageSize=50');
  }

  /// 고양이 병원 방문 기록과 선택적인 연결 지출을 함께 생성합니다.
  Future<JsonMap> createCatMedicalVisit({
    required int catId,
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
      '/cats/$catId/medical-visits',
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

  /// 고양이 병원 방문 기록과 연결 비용 정보를 수정합니다.
  Future<JsonMap> updateCatMedicalVisit({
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
    if (isSensitive != null) body['isSensitive'] = isSensitive;
    return _request<JsonMap>(
      'PATCH',
      '/cat-medical-visits/$visitId',
      body: body,
    );
  }

  /// 고양이 병원 방문 기록을 삭제합니다.
  Future<JsonMap> deleteCatMedicalVisit(int visitId) {
    return _request<JsonMap>('DELETE', '/cat-medical-visits/$visitId');
  }

  /// 고양이 병원 방문 기록에 연결된 첨부 목록을 가져옵니다.
  Future<List<JsonMap>> catVisitAttachments(int visitId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/cat-medical-visits/$visitId/attachments',
    );
    return data.cast<JsonMap>();
  }

  /// 고양이 병원 방문 기록에 영수증 또는 문서 파일을 업로드합니다.
  Future<JsonMap> uploadCatVisitAttachment({
    required int visitId,
    required String fileType,
    required String filename,
    required Uint8List bytes,
  }) async {
    final uri = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/$'), '')}/cat-medical-visits/$visitId/attachments',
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

  /// 고양이 방문 첨부 파일을 바이너리 데이터로 내려받습니다.
  Future<Uint8List> downloadCatAttachment(int attachmentId) async {
    final uri = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/$'), '')}/cat-attachments/$attachmentId/download',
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

  /// 고양이 방문 첨부 파일을 서버와 저장소에서 삭제합니다.
  Future<JsonMap> deleteCatAttachment(int attachmentId) {
    return _request<JsonMap>('DELETE', '/cat-attachments/$attachmentId');
  }

  /// 고양이 지출 내역을 조회합니다.
  Future<List<JsonMap>> catExpenses(int catId) async {
    return _pagedList('/cats/$catId/expenses?pageSize=50');
  }

  /// 반려견 지출 통계 카드에 표시할 기간별 합계와 월별 추이를 조회합니다.
  Future<JsonMap> expenseStats(int dogId) {
    return _request<JsonMap>('GET', '/dogs/$dogId/expenses/stats');
  }

  /// 고양이 지출 통계 카드에 표시할 기간별 합계와 월별 추이를 조회합니다.
  Future<JsonMap> catExpenseStats(int catId) {
    return _request<JsonMap>('GET', '/cats/$catId/expenses/stats');
  }

  /// 고양이 지출 내역을 생성하고 비용 예측 근거로 활용될 정보를 보냅니다.
  Future<JsonMap> createCatExpense({
    required int catId,
    required String category,
    required num amount,
    String? expenseDate,
    String? vendorName,
    String? memo,
    bool isSensitive = false,
  }) {
    return _request<JsonMap>(
      'POST',
      '/cats/$catId/expenses',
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

  /// 고양이 지출 내역의 금액, 날짜, 카테고리, 민감 여부를 수정합니다.
  Future<JsonMap> updateCatExpense({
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
    if (isSensitive != null) body['isSensitive'] = isSensitive;
    return _request<JsonMap>('PATCH', '/cat-expenses/$expenseId', body: body);
  }

  /// 고양이 지출 내역을 삭제합니다.
  Future<JsonMap> deleteCatExpense(int expenseId) {
    return _request<JsonMap>('DELETE', '/cat-expenses/$expenseId');
  }

  /// 고양이의 질환과 건강 상태 목록을 가져옵니다.
  Future<List<JsonMap>> catConditions(int catId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/cats/$catId/conditions',
    );
    return data.cast<JsonMap>();
  }

  /// 고양이 질환 정보를 새로 등록하고 민감 기록 여부를 함께 전달합니다.
  Future<JsonMap> createCatCondition({
    required int catId,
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
      '/cats/$catId/conditions',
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

  /// 고양이 질환의 유형, 심각도, 상태와 민감 설정을 수정합니다.
  Future<JsonMap> updateCatCondition({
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
    if (isSensitive != null) body['isSensitive'] = isSensitive;
    return _request<JsonMap>(
      'PATCH',
      '/cat-conditions/$conditionId',
      body: body,
    );
  }

  /// 고양이 질환 기록을 삭제합니다.
  Future<JsonMap> deleteCatCondition(int conditionId) {
    return _request<JsonMap>('DELETE', '/cat-conditions/$conditionId');
  }

  /// 고양이의 복약 기록 목록을 가져옵니다.
  Future<List<JsonMap>> catMedications(int catId) async {
    final data = await _request<List<dynamic>>(
      'GET',
      '/cats/$catId/medications',
    );
    return data.cast<JsonMap>();
  }

  /// 고양이 복약 이름, 용량, 주기와 처방 정보를 새로 저장합니다.
  Future<JsonMap> createCatMedication({
    required int catId,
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
      '/cats/$catId/medications',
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

  /// 고양이 복약 기록의 활성 여부와 상세 정보를 수정합니다.
  Future<JsonMap> updateCatMedication({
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
    if (isSensitive != null) body['isSensitive'] = isSensitive;
    return _request<JsonMap>(
      'PATCH',
      '/cat-medications/$medicationId',
      body: body,
    );
  }

  /// 고양이 복약 기록을 삭제합니다.
  Future<JsonMap> deleteCatMedication(int medicationId) {
    return _request<JsonMap>('DELETE', '/cat-medications/$medicationId');
  }

  /// 고양이의 최신 월간 비용 예측 결과를 조회합니다.
  Future<JsonMap> latestCatForecast(int catId) {
    return _request<JsonMap>('GET', '/cats/$catId/cost-forecasts/latest');
  }

  /// 고양이 기록을 바탕으로 비용 예측을 다시 계산하도록 요청합니다.
  Future<JsonMap> recalculateCatForecast(int catId) {
    return _request<JsonMap>('POST', '/cats/$catId/cost-forecasts/recalculate');
  }

  /// 고양이 비용 예측 결과의 최근 이력을 조회합니다.
  Future<List<JsonMap>> catForecastHistory(int catId) async {
    return _pagedList('/cats/$catId/cost-forecasts/history?pageSize=30');
  }

  /// 고양이의 최근 건강 기록을 요약한 병원 방문 리포트를 생성합니다.
  Future<JsonMap> generateCatVisitReport(int catId) {
    return _request<JsonMap>('POST', '/cats/$catId/visit-reports');
  }

  /// 고양이의 최신 병원 방문 리포트가 있으면 가져오고 없으면 null을 반환합니다.
  Future<JsonMap?> latestCatVisitReport(int catId) {
    return _request<JsonMap?>('GET', '/cats/$catId/visit-reports/latest');
  }

  /// 고양이 병원 방문 리포트 생성 이력을 조회합니다.
  Future<List<JsonMap>> catVisitReports(int catId) async {
    return _pagedList('/cats/$catId/visit-reports?pageSize=20');
  }

  // ─────────────────────────────────────────────────────────────────────────

  Future<List<JsonMap>> _pagedList(String path) async {
    final data = await _request<JsonMap>('GET', path);
    return (data['items'] as List<dynamic>? ?? []).cast<JsonMap>();
  }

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

/// 플랫폼별 네트워크 환경에 맞는 기본 백엔드 API 주소를 결정합니다.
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

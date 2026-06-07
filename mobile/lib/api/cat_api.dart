part of 'api_client.dart';

/// 반려묘 프로필, 일정, 기록, 예측/리포트 API를 묶은 기능 mixin입니다.
mixin CatApi on ApiClientCore {
  // ── Cat API methods ──────────────────────────────────────────────────────

  /// 현재 사용자에게 보이는 고양이 목록을 조회합니다.
  Future<List<Cat>> cats() {
    return _dtoList<Cat>('/cats', Cat.fromJson);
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
  Future<List<PetMember>> catMembers(int catId) {
    return _dtoList<PetMember>('/cats/$catId/members', PetMember.fromJson);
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
  Future<List<CareSchedule>> catCareSchedules(int catId) {
    return _dtoList<CareSchedule>(
      '/cats/$catId/care-schedules?status=pending',
      CareSchedule.fromJson,
    );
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
  /// 현재 선택된 고양이의 쓰기 권한은 서버에서 검증합니다.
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
  Future<List<HealthLog>> catHealthLogs(int catId) {
    return _pagedDtoList<HealthLog>(
      '/cats/$catId/health-logs?pageSize=50',
      HealthLog.fromJson,
    );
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
  Future<List<MedicalVisit>> catMedicalVisits(int catId) {
    return _pagedDtoList<MedicalVisit>(
      '/cats/$catId/medical-visits?pageSize=50',
      MedicalVisit.fromJson,
    );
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
  Future<List<Attachment>> catVisitAttachments(int visitId) {
    return _dtoList<Attachment>(
      '/cat-medical-visits/$visitId/attachments',
      Attachment.fromJson,
    );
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
  Future<List<Expense>> catExpenses(int catId) {
    return _pagedDtoList<Expense>(
      '/cats/$catId/expenses?pageSize=50',
      Expense.fromJson,
    );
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
  Future<List<Condition>> catConditions(int catId) {
    return _dtoList<Condition>(
      '/cats/$catId/conditions',
      Condition.fromJson,
    );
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
  Future<List<Medication>> catMedications(int catId) {
    return _dtoList<Medication>(
      '/cats/$catId/medications',
      Medication.fromJson,
    );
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
  Future<List<CostForecast>> catForecastHistory(int catId) {
    return _pagedDtoList<CostForecast>(
      '/cats/$catId/cost-forecasts/history?pageSize=30',
      CostForecast.fromJson,
    );
  }

  /// 고양이의 최근 건강 기록을 요약한 병원 방문 리포트를 생성합니다.
  Future<JsonMap> generateCatVisitReport(int catId) {
    return _request<JsonMap>('POST', '/cats/$catId/visit-reports');
  }

  /// 고양이의 최신 병원 방문 리포트가 있으면 가져오고 없으면 null을 반환합니다.
  Future<VisitReport?> latestCatVisitReport(int catId) {
    return _nullableDto<VisitReport>(
      'GET',
      '/cats/$catId/visit-reports/latest',
      VisitReport.fromJson,
    );
  }

  /// 고양이 병원 방문 리포트 생성 이력을 조회합니다.
  Future<List<VisitReport>> catVisitReports(int catId) {
    return _pagedDtoList<VisitReport>(
      '/cats/$catId/visit-reports?pageSize=20',
      VisitReport.fromJson,
    );
  }
}

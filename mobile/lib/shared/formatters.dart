part of '../main.dart';

/// 주요 저장/진입 버튼의 공통 색상과 크기를 정의합니다.
ButtonStyle _primaryButtonStyle() {
  return FilledButton.styleFrom(
    backgroundColor: _primary,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(54),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
  );
}

/// 대시보드 탭 enum을 앱바에 표시할 한국어 제목으로 바꿉니다.
String _tabTitle(_DashboardTab tab) {
  return switch (tab) {
    _DashboardTab.today => '오늘 해야 할 일',
    _DashboardTab.records => '기록 아카이브',
    _DashboardTab.health => '건강 관리',
    _DashboardTab.reports => '리포트와 예측',
  };
}

/// 질환 유형 코드를 사용자가 이해할 수 있는 한국어 라벨로 바꿉니다.
String _conditionTypeLabel(String? value) {
  return switch (value) {
    'allergy' => '알레르기',
    'injury' => '부상',
    _ => '만성 질환',
  };
}

/// 멤버십 권한 코드를 공동 보호자 역할 라벨로 변환합니다.
String _roleLabel(String? value) {
  return switch (value) {
    'owner' => 'Owner',
    'editor' => 'Editor',
    'viewer' => 'Viewer',
    _ => '-',
  };
}

/// 감사 로그 액션 코드를 최근 활동 문구로 변환합니다.
String _activityActionLabel(String? value) {
  return switch (value) {
    'create' => '작성',
    'update' => '수정',
    'delete' => '삭제',
    'complete' => '완료',
    'skip' => '건너뜀',
    'upsert' => '초대',
    'remove' => '제거',
    _ => value ?? '',
  };
}

/// 공동 보호자 JSON에서 이름, 이메일, 역할을 조합한 표시 문자열을 만듭니다.
String _memberLabel(JsonMap member) {
  final user = member['user'] as JsonMap?;
  final name = user?['name'] as String?;
  final email = user?['email'] as String?;
  final role = member['role'] as String?;
  final parts = <String>[];
  if (name != null && name.isNotEmpty) {
    parts.add(name);
  } else if (email != null && email.isNotEmpty) {
    parts.add(email);
  }
  if (role != null) {
    parts.add(_roleLabel(role));
  }
  return parts.join(' · ');
}

/// ISO 날짜 문자열을 yyyy.MM.dd 화면 표기 형식으로 변환합니다.
String _formatDate(String? value) {
  final date = value == null ? null : DateTime.tryParse(value);
  if (date == null) return '';
  return DateFormat('yyyy.MM.dd').format(date);
}

/// 서버 날짜 문자열을 에디터 입력칸에서 쓰는 yyyy-MM-dd 형식으로 정규화합니다.
String? _dateInput(String? value) {
  final date = value == null ? null : DateTime.tryParse(value);
  if (date == null) return null;
  return DateFormat('yyyy-MM-dd').format(date);
}

/// 숫자 금액을 한국 원화 표기 문자열로 변환합니다.
String _won(Object? value) {
  final amount = _asNum(value) ?? 0;
  return '${NumberFormat.decimalPattern('ko_KR').format(amount.round())}원';
}

/// 체중 추세 JSON을 증가, 감소, 유지 문구로 요약합니다.
String _weightTrendLabel(JsonMap? trend) {
  if (trend == null) return '기록 부족';
  final deltaKg = _asNum(trend['deltaKg']) ?? 0;
  if (deltaKg == 0) return '변화 없음';
  final direction = deltaKg > 0 ? '증가' : '감소';
  return '$direction ${deltaKg.abs().toStringAsFixed(1)}kg';
}

/// 리포트 심각도 코드에 맞춰 카드 강조 색상을 반환합니다.
Color _reportSeverityColor(String? value) {
  return switch (value) {
    'high' => _danger,
    'medium' => _expense,
    'low' => _health,
    _ => _primary,
  };
}

/// 리포트 심각도 코드를 한국어 위험도 라벨로 변환합니다.
String _reportSeverityLabel(String? value) {
  return switch (value) {
    'high' => '중요',
    'medium' => '확인',
    'low' => '참고',
    _ => value ?? '',
  };
}

/// 케어 실패 원인 코드를 일정 카드에 표시할 문구로 바꿉니다.
String? _careFailureLabel(String? value) {
  return switch (value) {
    'missed_repeated' => '반복 지연: 담당자 확인 필요',
    'overdue' => '예정일 지남',
    'due_today' => '오늘까지',
    'due_soon' => '이번 주 예정',
    _ => null,
  };
}

/// 케어 실패 원인에 따라 일정 카드의 강조 색을 선택합니다.
Color _careFailureColor(String? value) {
  return switch (value) {
    'missed_repeated' => _danger,
    'overdue' => _expense,
    'due_today' => _primary,
    _ => _health,
  };
}

/// 케어 일정 목록을 예정일 오름차순으로 정렬하기 위한 비교 함수입니다.
int _compareScheduleDate(JsonMap a, JsonMap b) {
  final left = DateTime.tryParse(a['dueDate'] as String? ?? '');
  final right = DateTime.tryParse(b['dueDate'] as String? ?? '');
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return left.compareTo(right);
}

/// 타임라인 기록을 이벤트 날짜 기준 최신순으로 정렬합니다.
int _compareByEventDateDesc(JsonMap a, JsonMap b) {
  final left = _bestDate(a);
  final right = _bestDate(b);
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return right.compareTo(left);
}

/// 활동 기록을 수정 시각 기준 최신순으로 정렬합니다.
int _compareByUpdatedAtDesc(JsonMap a, JsonMap b) {
  final left = DateTime.tryParse(
    a['updatedAt'] as String? ?? a['createdAt'] as String? ?? '',
  );
  final right = DateTime.tryParse(
    b['updatedAt'] as String? ?? b['createdAt'] as String? ?? '',
  );
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return right.compareTo(left);
}

DateTime? _bestDate(JsonMap item) {
  const candidates = [
    'recordedAt',
    'expenseDate',
    'visitDate',
    'eventAt',
    'updatedAt',
    'createdAt',
  ];
  for (final key in candidates) {
    final value = item[key] as String?;
    final date = value == null ? null : DateTime.tryParse(value);
    if (date != null) return date;
  }
  return null;
}

/// JSON 숫자 값이 int, num, 문자열 어떤 형태로 와도 안전하게 int로 변환합니다.
int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

JsonMap? _jsonMapOrNull(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, dynamic item) => MapEntry(key.toString(), item));
  }
  return null;
}

/// 서버 응답의 동적 리스트를 화면에서 쓰는 JsonMap 리스트로 정규화합니다.
List<JsonMap> _jsonMapList(Object? value) {
  if (value is! List) return const [];
  return value.map(_jsonMapOrNull).whereType<JsonMap>().toList(growable: false);
}

num? _asNum(Object? value) {
  if (value is num) return value;
  if (value is String) return num.tryParse(value);
  return null;
}

/// 예측과 실제 지출의 일치 유형 코드를 리포트 설명 문구로 바꿉니다.
String _forecastMatchTypeLabel(String? value) {
  return switch (value) {
    'exact' => '견종 직접 매칭',
    'mixed' => '믹스/혼합견 규칙',
    'size_fallback' => '체중 기반 대체',
    _ => '기본 프로필',
  };
}

/// 예측 상세 JSON을 카드 안에서 읽을 수 있는 핵심 문장 목록으로 압축합니다.
List<String> _plainForecastSummary({
  required JsonMap? forecast,
  required JsonMap? breedProfile,
}) {
  final assumptions = forecast?['assumptions'] as JsonMap?;
  final breakdown = forecast?['breakdown'] as JsonMap?;
  final historyModel = assumptions?['historyModel'] as JsonMap?;
  final clinicFeeModel = assumptions?['clinicFeeModel'] as JsonMap?;
  final confidenceLevel = forecast?['confidenceLevel'] as String?;
  final breedName = breedProfile?['displayName'] as String? ?? '입력한 프로필';
  final sizeLabel = breedProfile?['sizeLabel'] as String?;
  final breedLabel = sizeLabel == null || sizeLabel.isEmpty
      ? breedName
      : '$breedName · $sizeLabel';
  final ageStage = assumptions?['ageStage'] as String?;
  final fixedHistoryWeight =
      ((_asNum(historyModel?['fixedHistoryWeight']) ?? 0) * 100).round();
  final medicalHistoryWeight =
      ((_asNum(historyModel?['medicalHistoryWeight']) ?? 0) * 100).round();
  final lines = <String>['$breedLabel 기준으로 사료, 미용, 기본 병원비를 먼저 잡았어요.'];

  if (ageStage != null && ageStage.isNotEmpty) {
    lines.add(_plainAgeStageLine(ageStage));
  }

  final plannedCare = _asNum(breakdown?['plannedCareCost']);
  final riskReserve = _asNum(breakdown?['riskAdjustedCost']);
  if (plannedCare != null && riskReserve != null) {
    lines.add(
      '예방접종, 검진처럼 계획 가능한 병원비는 ${_won(plannedCare)}, 갑작스러운 진료 대비금은 ${_won(riskReserve)}으로 나눴어요.',
    );
  }

  if (fixedHistoryWeight > 0 || medicalHistoryWeight > 0) {
    lines.add(
      '최근 입력한 지출 기록은 생활비에 약 $fixedHistoryWeight%, 병원비에 약 $medicalHistoryWeight% 반영했어요.',
    );
  } else {
    lines.add('아직 지출 기록이 적어서 프로필, 체중, 평균적인 병원비 기준을 더 많이 사용했어요.');
  }

  if (clinicFeeModel?['available'] == true) {
    final weightBracket = clinicFeeModel?['weightBracketKg'];
    final weightText = weightBracket == null ? '' : ' 체중 $weightBracket kg에 맞춰';
    lines.add('병원비가 너무 낮게 잡히지 않도록$weightText 기본 진료비를 보정했어요.');
  }

  lines.add(_plainConfidenceLine(confidenceLevel));
  return lines;
}

/// 나이 단계 설명에서 중복 접두어를 제거해 짧은 문장으로 정리합니다.
String _plainAgeStageLine(String value) {
  return switch (value) {
    '성장기' => '성장기라 예방접종과 초기 검진 비용을 조금 더 잡았어요.',
    '시니어' => '나이가 많아 정기 검진과 병원비 여유분을 더 잡았어요.',
    '노령기' => '나이가 많아 정기 검진과 병원비 여유분을 더 잡았어요.',
    '고령묘' => '나이가 많아 정기 검진과 병원비 여유분을 더 잡았어요.',
    _ => '현재 나이에 맞춰 검진과 병원비 여유분을 조정했어요.',
  };
}

/// 예측 신뢰도 코드를 사용자가 이해할 수 있는 설명 문장으로 변환합니다.
String _plainConfidenceLine(String? value) {
  return switch (value) {
    'high' => '기록이 충분해서 이번 예측은 비교적 안정적인 편이에요.',
    'medium' => '기록이 어느 정도 있어 예측 정확도가 중간 정도예요.',
    _ => '기록이 더 쌓이면 이 금액은 더 개인화될 수 있어요.',
  };
}

/// 예측 동인 라벨의 내부 접두어를 제거해 화면용 라벨로 정리합니다.
String _plainForecastDriverLabel(String label) {
  if (label.contains('기본 식비')) return '사료비';
  if (label.contains('미용') || label.contains('코트')) return '미용비';
  if (label.contains('고정지출')) return '최근 입력한 생활비';
  if (label.contains('보험')) return '보험료';
  if (label.contains('예방관리 기준')) return '기본 병원 관리비';
  if (label.contains('예방관리 앵커')) return '기본 병원비 보정';
  if (label.contains('추가 검진')) return '나이에 따른 검진비';
  if (label.contains('반복 의료비')) return '최근 반복 병원비';
  if (label.contains('질환') || label.contains('복약')) return '질환/복약 관리비';
  if (label.contains('체중')) return '체중 관리비';
  if (label.contains('돌발진료')) return '갑작스러운 병원비 대비';
  if (label.contains('검사·입원')) return '검사/입원 대비금';
  if (label.contains('변동성')) return '들쭉날쭉한 병원비';
  if (label.contains('병원 방문')) return '최근 병원 방문 횟수';
  if (label.endsWith('리스크')) return label.replaceAll(' 리스크', '');
  return label;
}

/// 예측 동인의 상세 근거 JSON을 자연스러운 한 문장으로 조합합니다.
String _plainForecastDriverReason(JsonMap driver) {
  final label = driver['label'] as String? ?? '';
  if (label.contains('기본 식비')) {
    return '체중에 맞춰 매달 필요한 사료비를 잡았어요.';
  }
  if (label.contains('미용') || label.contains('코트')) {
    return '품종 특성상 필요한 미용과 털 관리 비용이에요.';
  }
  if (label.contains('고정지출')) {
    return '최근 입력한 사료, 미용, 용품비 기록을 반영했어요.';
  }
  if (label.contains('보험')) {
    return '보험 가입 여부와 보험료 기록을 반영했어요.';
  }
  if (label.contains('예방관리 기준')) {
    return '검진, 예방접종, 예방약처럼 미리 계획할 수 있는 병원비예요.';
  }
  if (label.contains('예방관리 앵커')) {
    return '기본 병원비가 너무 낮게 잡히지 않도록 보정했어요.';
  }
  if (label.contains('추가 검진')) {
    return '나이에 따라 더 자주 필요한 검진 비용을 더했어요.';
  }
  if (label.contains('반복 의료비')) {
    return '최근 반복해서 쓴 병원비가 있으면 앞으로도 일부 이어질 수 있어요.';
  }
  if (label.contains('질환') || label.contains('복약')) {
    return '현재 등록된 질환이나 복용 중인 약이 있어 관리비를 더 잡았어요.';
  }
  if (label.contains('체중')) {
    return '목표 체중과 차이가 있으면 관리 비용이 조금 더 들 수 있어요.';
  }
  if (label.contains('돌발진료')) {
    return '갑자기 병원에 가거나 검사를 받을 상황에 대비한 금액이에요.';
  }
  if (label.contains('검사·입원')) {
    return '입원, 엑스선, 초음파처럼 큰 병원비가 생길 수 있는 상황을 대비했어요.';
  }
  if (label.contains('변동성')) {
    return '최근 병원비가 들쭉날쭉하면 여유 비용을 더 잡아요.';
  }
  if (label.contains('병원 방문')) {
    return '최근 병원 방문이 많을수록 다음 병원비 가능성도 높게 봐요.';
  }
  return '이 항목이 월 예상 비용에 영향을 줬어요.';
}

/// 예측 인사이트 심각도에 맞춰 아이콘과 배지 색상을 선택합니다.
Color _forecastInsightColor(String? value) {
  return switch (value) {
    'attention' => _primary,
    'confidence' => _secondary,
    'action' => _hospital,
    _ => _textMuted,
  };
}

IconData _forecastInsightIcon(String? value) {
  return switch (value) {
    'attention' => Icons.priority_high_rounded,
    'confidence' => Icons.insights_rounded,
    'action' => Icons.task_alt_rounded,
    _ => Icons.info_outline_rounded,
  };
}

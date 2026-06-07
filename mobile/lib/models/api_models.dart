import 'dart:collection';

/// 서버 응답이 아직 전부 DTO화되지 않은 구간과 typed DTO가 함께 쓰는 JSON map 타입입니다.
typedef JsonMap = Map<String, dynamic>;

/// 서버 JSON 객체를 보존하면서 화면 코드가 점진적으로 typed DTO로 이동할 수 있게 하는 기본 모델입니다.
abstract class ApiObject extends MapBase<String, dynamic> {
  ApiObject(JsonMap json) : _json = Map<String, dynamic>.from(json);

  final JsonMap _json;

  JsonMap toJson() => Map<String, dynamic>.from(_json);

  @override
  Iterable<String> get keys => _json.keys;

  @override
  dynamic operator [](Object? key) => _json[key];

  @override
  void operator []=(String key, dynamic value) {
    _json[key] = value;
  }

  @override
  void clear() => _json.clear();

  @override
  dynamic remove(Object? key) => _json.remove(key);
}

/// 알 수 없는 JSON 값을 화면에서 안전하게 읽을 수 있는 객체 map으로 정규화합니다.
JsonMap jsonMap(Object? value) {
  if (value == null) return <String, dynamic>{};
  if (value is ApiObject) return value.toJson();
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

/// 서버 배열 응답을 DTO 리스트로 변환하고, 배열이 아니면 빈 리스트로 낮춥니다.
List<T> jsonList<T extends ApiObject>(
  Object? value,
  T Function(JsonMap json) fromJson,
) {
  final items = value is List ? value : const [];
  return items.map((item) => fromJson(jsonMap(item))).toList(growable: false);
}

/// 인증된 사용자 프로필 응답입니다.
class User extends ApiObject {
  User(super.json);
  factory User.fromJson(JsonMap json) => User(json);
}

/// 로그인/회원가입 성공 시 내려오는 세션 응답입니다.
class AuthSession extends ApiObject {
  AuthSession(super.json);
  factory AuthSession.fromJson(JsonMap json) => AuthSession(json);

  String? get accessToken => this['accessToken'] as String?;
}

/// 반려견 프로필 응답입니다.
class Dog extends ApiObject {
  Dog(super.json);
  factory Dog.fromJson(JsonMap json) => Dog(json);
}

/// 반려묘 프로필 응답입니다.
class Cat extends ApiObject {
  Cat(super.json);
  factory Cat.fromJson(JsonMap json) => Cat(json);
}

/// 돌봄 일정과 케어 플랜 메타데이터 응답입니다.
class CareSchedule extends ApiObject {
  CareSchedule(super.json);
  factory CareSchedule.fromJson(JsonMap json) => CareSchedule(json);
}

/// 체중, 증상, 배변 등 건강 기록 응답입니다.
class HealthLog extends ApiObject {
  HealthLog(super.json);
  factory HealthLog.fromJson(JsonMap json) => HealthLog(json);
}

/// 지출 내역과 비용 분류 응답입니다.
class Expense extends ApiObject {
  Expense(super.json);
  factory Expense.fromJson(JsonMap json) => Expense(json);
}

/// 병원 방문 기록과 연결 비용 요약 응답입니다.
class MedicalVisit extends ApiObject {
  MedicalVisit(super.json);
  factory MedicalVisit.fromJson(JsonMap json) => MedicalVisit(json);
}

/// 병원 방문에 연결된 영수증/문서 첨부 응답입니다.
class Attachment extends ApiObject {
  Attachment(super.json);
  factory Attachment.fromJson(JsonMap json) => Attachment(json);
}

/// 질환 또는 건강 상태 기록 응답입니다.
class Condition extends ApiObject {
  Condition(super.json);
  factory Condition.fromJson(JsonMap json) => Condition(json);
}

/// 복약 기록 응답입니다.
class Medication extends ApiObject {
  Medication(super.json);
  factory Medication.fromJson(JsonMap json) => Medication(json);
}

/// 비용 예측 엔진 결과 응답입니다.
class CostForecast extends ApiObject {
  CostForecast(super.json);
  factory CostForecast.fromJson(JsonMap json) => CostForecast(json);
}

/// 병원 방문 리포트 생성 결과와 공유 메타데이터 응답입니다.
class VisitReport extends ApiObject {
  VisitReport(super.json);
  factory VisitReport.fromJson(JsonMap json) => VisitReport(json);
}

/// 작성자, 담당자, 편집 가능 여부 등 협업 메타데이터 응답입니다.
class Collaboration extends ApiObject {
  Collaboration(super.json);
  factory Collaboration.fromJson(JsonMap json) => Collaboration(json);
}

/// 반려동물을 함께 관리하는 가족 구성원 응답입니다.
class PetMember extends ApiObject {
  PetMember(super.json);
  factory PetMember.fromJson(JsonMap json) => PetMember(json);
}

/// Today 탭 대시보드 요약 응답입니다.
class Dashboard extends ApiObject {
  Dashboard(super.json);
  factory Dashboard.fromJson(JsonMap json) => Dashboard(json);
}

/// 지출 통계 카드와 월별 추이 응답입니다.
class ExpenseStats extends ApiObject {
  ExpenseStats(super.json);
  factory ExpenseStats.fromJson(JsonMap json) => ExpenseStats(json);
}

/// 기록 탭 통합 타임라인 항목 응답입니다.
class TimelineItem extends ApiObject {
  TimelineItem(super.json);
  factory TimelineItem.fromJson(JsonMap json) => TimelineItem(json);
}

/// 가족 협업 변경 이력 피드 항목 응답입니다.
class ActivityEvent extends ApiObject {
  ActivityEvent(super.json);
  factory ActivityEvent.fromJson(JsonMap json) => ActivityEvent(json);
}

/// 반려동물 삭제 전에 함께 제거될 데이터 요약 응답입니다.
class DeletePreview extends ApiObject {
  DeletePreview(super.json);
  factory DeletePreview.fromJson(JsonMap json) => DeletePreview(json);
}

/// 생성/수정/삭제 API의 공통 결과 응답을 담는 DTO입니다.
class MutationResult extends ApiObject {
  MutationResult(super.json);
  factory MutationResult.fromJson(JsonMap json) => MutationResult(json);
}

/// page/pageSize 기반 목록 응답과 DTO item 목록을 함께 담는 래퍼입니다.
class PagedList<T extends ApiObject> extends ApiObject {
  PagedList(super.json, this.items);

  final List<T> items;

  factory PagedList.fromJson(JsonMap json, T Function(JsonMap json) fromJson) {
    return PagedList<T>(json, jsonList<T>(json['items'], fromJson));
  }
}

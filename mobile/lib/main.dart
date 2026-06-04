// 이 파일은 Flutter 모바일 앱의 화면, 상태, 주요 사용자 흐름을 담은 핵심 진입점입니다.
// 로그인, 온보딩, 대시보드, 기록 입력, 가족 협업, 리포트 화면이 한 앱 상태를 공유하며 움직입니다.
// 새 화면이나 상태를 추가할 때는 세션 복원, 선택된 반려견, 권한별 버튼 노출이 함께 맞는지 확인해야 합니다.

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'api/api_client.dart';
import 'services/local_notification_service.dart';
import 'services/session_store.dart';

// 앱 전체에서 공유하는 색상 토큰입니다. 화면마다 임의 색을 쓰지 않고
// 이 상수들을 통해 브랜드 톤과 상태 색상을 일관되게 유지합니다.
const _bg = Color(0xFFFFF8F4);
const _surface = Color(0xFFFFFFFF);
const _surfaceSoft = Color(0xFFFFEFE7);
const _surfaceBorder = Color(0xFFE7CEC3);
const _text = Color(0xFF1F1B17);
const _textMuted = Color(0xFF6D5D57);
const _primary = Color(0xFF9B4428);
const _primarySoft = Color(0xFFE68967);
const _secondary = Color(0xFF4A654A);
const _health = Color(0xFF7BA7CC);
const _hospital = Color(0xFF9B89B3);
const _expense = Color(0xFFE3B65C);
const _danger = Color(0xFFD9534F);

// 백엔드가 내려주는 비용 카테고리 코드를 사용자가 읽을 수 있는
// 한국어 라벨로 바꾸는 표입니다. 서버와 키 값이 맞아야 화면 표시가 깨지지 않습니다.
const _expenseCategoryLabels = {
  'food': '사료',
  'snack': '간식',
  'grooming': '미용',
  'insurance': '보험',
  'supplies': '용품',
  'hospital': '병원',
  'medication': '복약',
  'checkup': '검진',
  'vaccine': '예방접종',
  'prevention': '예방약',
  'dental_care': '치과관리',
  'emergency': '응급',
  'surgery': '수술',
  'dental_treatment': '치과치료',
  'skin_treatment': '피부·귀 치료',
  'eye_treatment': '안과치료',
  'joint_treatment': '관절치료',
  'digestive_treatment': '소화기치료',
  'other': '기타',
};

// 돌봄 일정 타입도 API에서는 안정적인 영문 코드로 오고,
// 화면에서는 이 표를 통해 한국어로 변환해서 보여줍니다.
const _scheduleTypeLabels = {
  'medication': '복약',
  'heartworm': '심장사상충',
  'deworming': '구충',
  'vaccine': '예방접종',
  'checkup': '건강검진',
  'grooming': '미용·위생',
  'custom': '기타',
};

// 루트 화면은 세션 확인 결과에 따라 부팅, 인증, 온보딩, 메인 앱 중 하나를 보여줍니다.
enum _RootPhase { booting, auth, onboarding, shell }

// 메인 대시보드의 하단 탭 상태입니다. API 데이터는 하나의 루트 상태에서 공유하고,
// 현재 탭만 바꿔서 같은 반려견 데이터를 여러 관점으로 보여줍니다.
enum _DashboardTab { today, records, health, reports }

// 앱 시작 시 Flutter 바인딩, 로컬 알림, API 클라이언트, 세션 저장소를 준비합니다.
// 여기서 만든 의존성은 테스트에서 교체할 수 있도록 PawPlanApp 생성자로 전달됩니다.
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

// MaterialApp의 테마와 앱 루트를 묶는 최상위 위젯입니다.
// 실제 데이터 로딩과 화면 전환은 아래 _PawPlanRoot가 담당하고,
// 이 클래스는 앱 전역 스타일과 의존성 주입만 책임집니다.
class PawPlanApp extends StatelessWidget {
  // 앱 전체에서 공유할 API 클라이언트, 알림 서비스, 세션 저장소를 선택적으로 주입받습니다.
  // 인자를 생략하면 실제 실행용 기본 구현을 만들고, 테스트에서는 가짜 구현을 넣어 화면만 검증할 수 있습니다.
  const PawPlanApp({
    super.key,
    ApiClient? apiClient,
    LocalNotificationService? notifications,
    SessionStore? sessionStore,
  }) : _apiClient = apiClient,
       _notifications = notifications,
       _sessionStore = sessionStore;

  final ApiClient? _apiClient;
  final LocalNotificationService? _notifications;
  final SessionStore? _sessionStore;

  @override
  // 현재 루트 단계에 맞는 최상위 화면을 선택합니다.
  // booting은 스플래시성 로딩, auth는 로그인, onboarding은 첫 반려견 등록, shell은 실제 앱 화면입니다.
  Widget build(BuildContext context) {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: _primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: _primary,
          secondary: _secondary,
          surface: _surface,
          onSurface: _text,
        );

    return MaterialApp(
      title: 'PawPlan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: _bg,
        fontFamily: 'Quicksand',
        textTheme: ThemeData.light().textTheme.apply(
          bodyColor: _text,
          displayColor: _text,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: _surface,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: const BorderSide(color: _surfaceBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(20),
            borderSide: const BorderSide(color: _primary, width: 1.5),
          ),
        ),
      ),
      home: _PawPlanRoot(
        apiClient: _apiClient ?? ApiClient(),
        notifications: _notifications ?? LocalNotificationService(),
        sessionStore: _sessionStore ?? SessionStore(),
      ),
    );
  }
}

// 로그인 여부와 첫 반려견 등록 여부를 판단해 어느 화면을 보여줄지 결정하는 루트 위젯입니다.
// 서버 데이터, 선택된 반려견, 가족 멤버, 알림 예약 상태가 이 상태 객체를 중심으로 동기화됩니다.
class _PawPlanRoot extends StatefulWidget {
  // 루트 상태가 사용할 외부 의존성을 명시적으로 받습니다.
  // 하위 화면은 이 객체들을 직접 만들지 않고 루트가 내려주는 콜백만 호출해 데이터 흐름을 단순하게 유지합니다.
  const _PawPlanRoot({
    required this.apiClient,
    required this.notifications,
    required this.sessionStore,
  });

  final ApiClient apiClient;
  final LocalNotificationService notifications;
  final SessionStore sessionStore;

  @override
  // 이 StatefulWidget을 실제로 움직이는 루트 상태 객체를 생성합니다.
  // 화면 전환과 서버 데이터 보관은 _PawPlanRootState가 담당합니다.
  State<_PawPlanRoot> createState() => _PawPlanRootState();
}

// 로그인, 온보딩, 대시보드 데이터를 하나의 상태 묶음으로 조정하는 루트 상태입니다.
// 서버 요청 결과를 각 탭에 필요한 리스트로 풀어 저장하고, 수정 작업 뒤에는 관련 목록을 다시 읽습니다.
class _PawPlanRootState extends State<_PawPlanRoot> {
  // 이 상태들은 서버에서 내려온 원본 JSON을 화면별로 나눠 들고 있습니다.
  // 작은 MVP에서는 별도 상태관리 라이브러리보다 루트 상태 하나가 데이터 흐름을 추적하기 쉽습니다.
  _RootPhase _phase = _RootPhase.booting;
  _DashboardTab _tab = _DashboardTab.today;
  bool _busy = false;
  String? _error;

  JsonMap? _dashboard;
  JsonMap? _forecast;
  JsonMap? _latestReport;

  final List<JsonMap> _dogs = [];
  final List<JsonMap> _schedules = [];
  final List<JsonMap> _healthLogs = [];
  final List<JsonMap> _expenses = [];
  final List<JsonMap> _medicalVisits = [];
  final List<JsonMap> _conditions = [];
  final List<JsonMap> _medications = [];
  final List<JsonMap> _visitReports = [];
  final List<JsonMap> _members = [];
  final List<JsonMap> _activity = [];

  int? _selectedDogId;

  // 현재 선택된 반려견 JSON을 찾습니다.
  // 선택 ID가 비어 있거나 더 이상 목록에 없으면 첫 번째 반려견을 기본값으로 사용해 화면이 빈 상태로 멈추지 않게 합니다.
  JsonMap? get _selectedDog {
    for (final dog in _dogs) {
      if (_asInt(dog['id']) == _selectedDogId) {
        return dog;
      }
    }
    return _dogs.isEmpty ? null : _dogs.first;
  }

  @override
  // 위젯이 처음 화면에 붙는 순간 세션 복원 절차를 시작합니다.
  // async 작업은 _bootstrap에 위임해 initState 자체는 Flutter 생명주기 규칙을 지키도록 짧게 둡니다.
  void initState() {
    super.initState();
    _bootstrap();
  }

  // 앱이 켜질 때 저장된 토큰을 확인하고, 유효하면 반려견 목록과 대시보드를 불러옵니다.
  // 토큰이 없거나 만료되면 서버 세션과 로컬 세션을 모두 정리하고 로그인 화면으로 보냅니다.
  Future<void> _bootstrap() async {
    final token = await widget.sessionStore.readToken();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() => _phase = _RootPhase.auth);
      return;
    }

    widget.apiClient.setSessionToken(token);
    try {
      await widget.apiClient.me();
      await _loadDogs(refreshDashboard: true);
    } catch (_) {
      widget.apiClient.clearSession();
      await widget.sessionStore.clear();
      if (!mounted) return;
      setState(() => _phase = _RootPhase.auth);
    }
  }

  // 여러 저장/삭제/불러오기 흐름에서 공통으로 쓰는 로딩 래퍼입니다.
  // 버튼 중복 입력을 막고, 실패 메시지를 루트 상태에 저장해 현재 화면에서 보여줄 수 있게 합니다.
  Future<T> _runBusy<T>(Future<T> Function() action) async {
    if (mounted) {
      setState(() {
        _busy = true;
        _error = null;
      });
    }
    try {
      return await action();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
      rethrow;
    } catch (_) {
      if (mounted) {
        setState(() => _error = '알 수 없는 오류가 발생했습니다.');
      }
      rethrow;
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  // 일부 보조 API는 실패해도 전체 대시보드 로딩을 막지 않아야 합니다.
  // 예측이나 최신 리포트가 아직 없을 때 null로 흡수해 핵심 목록 화면은 계속 보여줍니다.
  Future<T?> _safeLoad<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  // 접근 가능한 반려견 목록을 다시 불러오고 선택 상태를 정리합니다.
  // 이전에 보고 있던 반려견이 여전히 있으면 유지하고, 없으면 첫 번째 반려견으로 자연스럽게 이동합니다.
  Future<void> _loadDogs({bool refreshDashboard = false}) async {
    final dogs = await widget.apiClient.dogs();
    final previousDogId = _selectedDogId;
    final nextDogId = dogs.any((dog) => _asInt(dog['id']) == previousDogId)
        ? previousDogId
        : (dogs.isEmpty ? null : _asInt(dogs.first['id']));

    if (!mounted) return;
    setState(() {
      _dogs
        ..clear()
        ..addAll(dogs);
      _selectedDogId = nextDogId;
    });

    if (dogs.isEmpty) {
      if (!mounted) return;
      setState(() {
        _phase = _RootPhase.onboarding;
        _clearDashboardData();
      });
      return;
    }

    if (refreshDashboard) {
      await _loadDashboard();
    }

    if (!mounted) return;
    setState(() => _phase = _RootPhase.shell);
  }

  // 선택된 반려견이 없거나 온보딩으로 돌아갈 때 화면 데이터 캐시를 모두 비웁니다.
  // 이전 반려견의 기록이 다음 화면에 잠깐이라도 남아 보이지 않도록 리스트를 직접 초기화합니다.
  void _clearDashboardData() {
    _dashboard = null;
    _forecast = null;
    _latestReport = null;
    _schedules.clear();
    _healthLogs.clear();
    _expenses.clear();
    _medicalVisits.clear();
    _conditions.clear();
    _medications.clear();
    _visitReports.clear();
    _members.clear();
    _activity.clear();
  }

  // 선택된 반려견의 화면 데이터 전체를 병렬로 불러옵니다.
  // 각 탭이 따로 요청하지 않게 루트에서 한 번에 채우고, 정렬까지 마쳐 하위 위젯은 렌더링만 담당합니다.
  Future<void> _loadDashboard() async {
    final dogId = _selectedDogId;
    if (dogId == null) return;

    final results = await Future.wait<dynamic>([
      widget.apiClient.dashboard(dogId),
      widget.apiClient.careSchedules(dogId),
      widget.apiClient.healthLogs(dogId),
      widget.apiClient.expenses(dogId),
      widget.apiClient.medicalVisits(dogId),
      widget.apiClient.conditions(dogId),
      widget.apiClient.medications(dogId),
      _safeLoad(() => widget.apiClient.latestForecast(dogId)),
      _safeLoad(() => widget.apiClient.latestVisitReport(dogId)),
      widget.apiClient.visitReports(dogId),
    ]);

    if (!mounted) return;
    setState(() {
      // 서버 응답 순서는 Future.wait 입력 순서와 같으므로, 각 슬롯을 화면별 로컬 캐시에 옮깁니다.
      // 정렬까지 여기서 끝내면 하위 탭은 데이터를 그대로 그리기만 하면 됩니다.
      _dashboard = results[0] as JsonMap;
      _schedules
        ..clear()
        ..addAll((results[1] as List<JsonMap>)..sort(_compareScheduleDate));
      _healthLogs
        ..clear()
        ..addAll((results[2] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _expenses
        ..clear()
        ..addAll((results[3] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _medicalVisits
        ..clear()
        ..addAll((results[4] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _conditions
        ..clear()
        ..addAll((results[5] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      _medications
        ..clear()
        ..addAll((results[6] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      _forecast = results[7] as JsonMap?;
      _latestReport = results[8] as JsonMap?;
      _visitReports
        ..clear()
        ..addAll((results[9] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      // 협업 정보는 dashboard 응답 안에 함께 오므로 별도 요청 없이 멤버와 활동 피드를 갱신합니다.
      // viewer 권한에서는 서버가 민감 기록을 숨긴 상태로 내려주기 때문에 UI는 받은 목록만 신뢰합니다.
      final collaboration = _dashboard?['collaboration'] as JsonMap?;
      _members
        ..clear()
        ..addAll(
          ((collaboration?['members'] as List<dynamic>?) ?? const [])
              .cast<JsonMap>(),
        );
      _activity
        ..clear()
        ..addAll(
          ((collaboration?['recentActivity'] as List<dynamic>?) ?? const [])
              .cast<JsonMap>(),
        );
    });

    // 화면 캐시가 최신 상태가 된 뒤 로컬 알림도 같은 일정 목록으로 맞춥니다.
    // 실패 시 UI 데이터는 이미 갱신되어 있으므로 알림 서비스 내부에서 플랫폼별 예외를 흡수합니다.
    await widget.notifications.syncCareReminders(_schedules);
  }

  // 사용자가 새로고침을 눌렀을 때 실행되는 메인 화면 갱신 진입점입니다.
  // 공통 busy/error 처리를 태우기 위해 _loadDashboard를 _runBusy로 감쌉니다.
  Future<void> _refreshShell() async {
    await _runBusy(_loadDashboard);
  }

  // 로그인 성공 후 토큰을 메모리와 보안 저장소에 모두 반영합니다.
  // 이어서 반려견 목록을 불러와 첫 사용자인지 기존 사용자인지에 따라 다음 화면을 결정합니다.
  Future<void> _login(String email, String password) async {
    await _runBusy(() async {
      await widget.apiClient.login(email: email, password: password);
      final token = widget.apiClient.accessToken;
      if (token != null) {
        await widget.sessionStore.saveToken(token);
      }
      await _loadDogs(refreshDashboard: true);
    });
  }

  // 회원가입 직후 자동 로그인을 수행합니다.
  // 사용자가 같은 정보를 다시 입력하지 않고 바로 온보딩 또는 메인 화면으로 이어지게 합니다.
  Future<void> _register(String email, String password, String name) async {
    await _runBusy(() async {
      await widget.apiClient.register(
        email: email,
        password: password,
        name: name,
      );
      await widget.apiClient.login(email: email, password: password);
      final token = widget.apiClient.accessToken;
      if (token != null) {
        await widget.sessionStore.saveToken(token);
      }
      await _loadDogs(refreshDashboard: true);
    });
  }

  // 첫 반려견 등록 화면에서 입력한 프로필과 질환 정보를 서버에 제출합니다.
  // 서버는 이 요청을 기준으로 기본 일정과 비용 예측까지 초기화합니다.
  Future<void> _submitOnboarding({
    required JsonMap dog,
    required List<JsonMap> conditions,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.onboardDog({
        'dog': dog,
        'conditions': conditions,
        'baseDate': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      });
      await _loadDogs(refreshDashboard: true);
    });
  }

  // 반려견 프로필 수정 내용을 저장합니다.
  // 현재 avatarBytes는 UI 확장을 위한 자리이며, 실제 서버 업로드가 붙기 전까지는 프로필 JSON만 갱신합니다.
  Future<void> _updateDog(JsonMap payload, {Uint8List? avatarBytes}) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.updateDog(dogId: dogId, payload: payload);
      await _loadDogs(refreshDashboard: true);
    });
  }

  // 새 돌봄 일정을 생성합니다.
  // 담당자와 반복 주기를 함께 보내 가족 협업 패널과 로컬 알림 예약이 같은 데이터를 보게 합니다.
  Future<void> _createSchedule({
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    int? repeatCycleDays,
    int? assignedToUserId,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCareSchedule(
        dogId: dogId,
        scheduleType: scheduleType,
        title: title,
        dueDate: dueDate,
        description: description,
        priority: priority,
        repeatCycleDays: repeatCycleDays,
        assignedToUserId: assignedToUserId,
      );
      await _loadDashboard();
    });
  }

  // 기존 돌봄 일정을 수정합니다.
  // 알림 사용 여부와 담당자를 포함해 저장한 뒤 대시보드를 다시 불러와 카드와 알림 예약을 동기화합니다.
  Future<void> _updateSchedule({
    required int scheduleId,
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    required bool reminderEnabled,
    int? repeatCycleDays,
    int? assignedToUserId,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateCareSchedule(
        scheduleId: scheduleId,
        scheduleType: scheduleType,
        title: title,
        dueDate: dueDate,
        description: description,
        priority: priority,
        reminderEnabled: reminderEnabled,
        repeatCycleDays: repeatCycleDays,
        assignedToUserId: assignedToUserId,
      );
      await _loadDashboard();
    });
  }

  // pending 일정을 건너뛰기 상태로 바꿉니다.
  // 반복 일정이면 서버가 다음 회차를 생성하므로 완료 후 전체 일정 목록을 다시 불러옵니다.
  Future<void> _skipSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.skipSchedule(scheduleId);
      await _loadDashboard();
    });
  }

  // pending 일정을 완료 상태로 바꿉니다.
  // 반복 일정의 다음 회차 생성과 활동 로그 기록은 서버가 처리하고, 앱은 최신 상태만 다시 표시합니다.
  Future<void> _completeSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.completeSchedule(scheduleId);
      await _loadDashboard();
    });
  }

  // 건강 로그를 새로 저장합니다.
  // 기록 시각은 현재 시간으로 두고, 민감 여부는 서버 권한 규칙이 적용할 수 있도록 함께 보냅니다.
  Future<void> _createHealthLog({
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive = false,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createHealthLog(
        dogId: dogId,
        logType: logType,
        title: title,
        memo: memo,
        recordedAt: DateTime.now().toIso8601String(),
        valueNumeric: valueNumeric,
        valueUnit: valueUnit,
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 건강 로그를 수정합니다.
  // 입력 폼에서 비운 숫자나 단위는 그대로 null/빈 값으로 전달해 서버가 기존 값 변경 여부를 판단하게 합니다.
  Future<void> _updateHealthLog({
    required int logId,
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive = false,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateHealthLog(
        logId: logId,
        logType: logType,
        title: title,
        memo: memo,
        recordedAt: DateTime.now().toIso8601String(),
        valueNumeric: valueNumeric,
        valueUnit: valueUnit,
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 건강 로그를 삭제합니다.
  // 삭제 후에는 최근 기록, 타임라인, 활동 피드가 모두 달라질 수 있어 대시보드 전체를 다시 불러옵니다.
  Future<void> _deleteHealthLog(int logId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteHealthLog(logId);
      await _loadDashboard();
    });
  }

  // 비용 기록을 새로 저장합니다.
  // 금액과 카테고리는 비용 예측 재계산의 입력이므로 저장 직후 최신 예측까지 다시 받습니다.
  Future<void> _createExpense({
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive = false,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createExpense(
        dogId: dogId,
        category: category,
        amount: amount,
        expenseDate: expenseDate,
        vendorName: vendorName,
        memo: memo,
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 비용 기록을 수정합니다.
  // 민감 여부가 바뀌면 viewer에게 보이는 목록도 달라지므로 전체 데이터 갱신을 수행합니다.
  Future<void> _updateExpense({
    required int expenseId,
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive = false,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateExpense(
        expenseId: expenseId,
        category: category,
        amount: amount,
        expenseDate: expenseDate,
        vendorName: vendorName,
        memo: memo,
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 비용 기록을 삭제합니다.
  // 서버에서 비용 예측을 다시 계산하므로 화면도 최신 예측과 비용 목록을 함께 갱신합니다.
  Future<void> _deleteExpense(int expenseId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteExpense(expenseId);
      await _loadDashboard();
    });
  }

  // 병원 방문 기록을 새로 저장합니다.
  // 선택적으로 같은 방문에 연결된 비용 기록도 함께 만들 수 있어, 병원비 입력 누락을 줄입니다.
  Future<void> _createMedicalVisit({
    required String hospitalName,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required num? expenseAmount,
    bool isSensitive = false,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await _runBusy(() async {
      await widget.apiClient.createMedicalVisit(
        dogId: dogId,
        hospitalName: hospitalName,
        visitDate: today,
        visitReason: symptoms.trim().isEmpty ? diagnosis : symptoms,
        symptoms: symptoms,
        diagnosis: diagnosis,
        treatment: treatment,
        prescribedItems: '',
        followUpDate: '',
        notes: '',
        expenseAmount: expenseAmount,
        expenseDate: today,
        expenseMemo: '병원 방문 지출',
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 병원 방문 기록을 수정합니다.
  // 진단, 처방, 후속 방문일, 민감 여부가 리포트와 타임라인에 반영되도록 저장 후 전체 데이터를 갱신합니다.
  Future<void> _updateMedicalVisit({
    required int visitId,
    required String hospitalName,
    required String visitReason,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required String prescribedItems,
    required String followUpDate,
    required String notes,
    bool isSensitive = false,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateMedicalVisit(
        visitId: visitId,
        hospitalName: hospitalName,
        visitReason: visitReason,
        symptoms: symptoms,
        diagnosis: diagnosis,
        treatment: treatment,
        prescribedItems: prescribedItems,
        followUpDate: followUpDate,
        notes: notes,
        isSensitive: isSensitive,
      );
      await _loadDashboard();
    });
  }

  // 병원 방문 기록을 삭제합니다.
  // 연결 첨부와 방문-비용 관계가 서버에서 정리되므로, 앱은 성공 후 최신 목록만 다시 표시합니다.
  Future<void> _deleteMedicalVisit(int visitId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteMedicalVisit(visitId);
      await _loadDashboard();
    });
  }

  // 질환 정보를 새로 저장합니다.
  // 질환은 장기 건강 상태와 비용 예측에 모두 영향을 주므로 저장 후 대시보드 전체를 갱신합니다.
  Future<void> _createCondition({
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCondition(
        dogId: dogId,
        conditionType: conditionType,
        conditionName: conditionName,
        severity: severity,
        diagnosedOn: diagnosedOn,
        status: status,
        notes: notes,
      );
      await _loadDashboard();
    });
  }

  // 질환 정보를 수정합니다.
  // 상태가 active에서 resolved로 바뀌는 경우도 예측과 건강 탭 표시가 달라지므로 전체 갱신을 사용합니다.
  Future<void> _updateCondition({
    required int conditionId,
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateCondition(
        conditionId: conditionId,
        conditionType: conditionType,
        conditionName: conditionName,
        severity: severity,
        diagnosedOn: diagnosedOn,
        status: status,
        notes: notes,
      );
      await _loadDashboard();
    });
  }

  // 질환 정보를 삭제합니다.
  // 삭제 이벤트는 가족 활동 피드에 남고, 비용 예측에서는 해당 질환 리스크가 빠집니다.
  Future<void> _deleteCondition(int conditionId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCondition(conditionId);
      await _loadDashboard();
    });
  }

  // 복약 정보를 새로 저장합니다.
  // 현재 복용 중인 약은 돌봄 리마인더와 방문 리포트 질문 생성에 쓰일 수 있습니다.
  Future<void> _createMedication({
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
  }) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createMedication(
        dogId: dogId,
        medicationName: medicationName,
        dosage: dosage,
        frequencyText: frequencyText,
        startedOn: startedOn,
        endedOn: endedOn,
        prescribedBy: prescribedBy,
        isActive: isActive,
        notes: notes,
      );
      await _loadDashboard();
    });
  }

  // 복약 정보를 수정합니다.
  // 복용 종료나 용량 변경도 건강 리포트의 중요한 맥락이므로 서버에 즉시 반영합니다.
  Future<void> _updateMedication({
    required int medicationId,
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateMedication(
        medicationId: medicationId,
        medicationName: medicationName,
        dosage: dosage,
        frequencyText: frequencyText,
        startedOn: startedOn,
        endedOn: endedOn,
        prescribedBy: prescribedBy,
        isActive: isActive,
        notes: notes,
      );
      await _loadDashboard();
    });
  }

  // 복약 정보를 삭제합니다.
  // 약 정보가 사라지면 건강 탭과 예측 설명이 달라질 수 있어 전체 데이터를 다시 불러옵니다.
  Future<void> _deleteMedication(int medicationId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteMedication(medicationId);
      await _loadDashboard();
    });
  }

  // 사용자가 비용 예측을 수동으로 다시 계산할 때 실행합니다.
  // 기록 정리를 마친 직후 최신 예측 설명을 보고 싶을 때 쓰는 액션입니다.
  Future<void> _recalculateForecast() async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.recalculateForecast(dogId);
      await _loadDashboard();
    });
  }

  // 현재 기록을 바탕으로 새 방문 리포트를 생성합니다.
  // 생성 완료 후 로컬 알림으로 피드백을 주고 최신 리포트 카드가 보이도록 대시보드를 갱신합니다.
  Future<void> _generateReport() async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.generateVisitReport(dogId);
      await _loadDashboard();
      final dogName = _selectedDog?['name'] as String? ?? '반려견';
      await widget.notifications.showReportReady(dogName);
    });
  }

  // 반려견 프로필 편집 화면을 열고, 저장 결과가 있으면 서버에 반영합니다.
  // Navigator 결과를 통해 편집 화면과 루트 상태를 느슨하게 연결합니다.
  Future<void> _openDogEditor() async {
    final dog = _selectedDog;
    if (dog == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DogEditorScreen(dog: dog, onSave: _updateDog),
      ),
    );
  }

  // 돌봄 일정 편집 화면을 엽니다.
  // existing이 있으면 수정 모드, 없으면 생성 모드로 동작하게 같은 화면을 재사용합니다.
  Future<void> _openScheduleEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ScheduleEditorScreen(
          existing: existing,
          members: _members,
          onCreate: _createSchedule,
          onUpdate: _updateSchedule,
        ),
      ),
    );
  }

  // 건강 로그 편집 화면을 엽니다.
  // 저장 결과의 id 존재 여부로 생성과 수정을 구분해 루트 액션을 호출합니다.
  Future<void> _openHealthLogEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _HealthLogEditorScreen(
          existing: existing,
          onCreate: _createHealthLog,
          onUpdate: _updateHealthLog,
        ),
      ),
    );
  }

  // 비용 기록 편집 화면을 엽니다.
  // 금액, 카테고리, 민감 여부를 입력받고 결과를 create/update API로 연결합니다.
  Future<void> _openExpenseEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ExpenseEditorScreen(
          existing: existing,
          onCreate: _createExpense,
          onUpdate: _updateExpense,
        ),
      ),
    );
  }

  // 병원 방문 편집 화면을 엽니다.
  // 방문 정보와 선택적 비용 생성 값을 받아 서버의 방문 기록 흐름으로 넘깁니다.
  Future<void> _openMedicalVisitEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _MedicalVisitEditorScreen(
          existing: existing,
          onCreate: _createMedicalVisit,
          onUpdate: _updateMedicalVisit,
        ),
      ),
    );
  }

  // 질환 편집 시트를 엽니다.
  // 화면 전체 전환보다 가벼운 입력 흐름이라 showModalBottomSheet로 현재 맥락을 유지합니다.
  Future<void> _openConditionEditor({JsonMap? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ConditionEditorSheet(
        existing: existing,
        onCreate: _createCondition,
        onUpdate: _updateCondition,
      ),
    );
  }

  // 복약 편집 시트를 엽니다.
  // 약 정보는 건강 탭 안에서 빠르게 추가/수정할 수 있도록 바텀시트로 처리합니다.
  Future<void> _openMedicationEditor({JsonMap? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MedicationEditorSheet(
        existing: existing,
        onCreate: _createMedication,
        onUpdate: _updateMedication,
      ),
    );
  }

  @override
  // 루트 단계에 맞춰 부팅, 인증, 온보딩, 메인 대시보드 중 하나를 선택해 렌더링합니다.
  // 이 switch가 앱의 최상위 라우터 역할을 하므로 단계 전환 상태만 바꾸면 화면이 자연스럽게 교체됩니다.
  Widget build(BuildContext context) {
    // _phase는 서버 세션 확인과 반려견 등록 여부를 모두 반영한 단일 화면 상태입니다.
    // 각 화면은 필요한 콜백만 받아 루트 상태를 직접 만지지 않도록 유지합니다.
    return switch (_phase) {
      _RootPhase.booting => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      _RootPhase.auth => _AuthScreen(
        busy: _busy,
        error: _error,
        onLogin: _login,
        onRegister: _register,
      ),
      _RootPhase.onboarding => _OnboardingScreen(
        busy: _busy,
        error: _error,
        onSubmit: _submitOnboarding,
      ),
      _RootPhase.shell => _buildShell(),
    };
  }

  // 메인 앱 화면의 공통 구조를 만듭니다.
  // 상단 선택 반려견, 현재 탭 콘텐츠, 하단 내비게이션, 오류/로딩 상태를 한곳에서 배치합니다.
  Widget _buildShell() {
    final dog = _selectedDog;
    final access = (_dashboard?['access'] as JsonMap?) ?? const {};
    // 편집 가능 여부는 서버 access 블록을 기준으로 계산합니다.
    // owner/editor 예외를 함께 둔 이유는 구버전 응답에서도 편집 버튼이 사라지지 않게 하기 위해서입니다.
    final canEditRecords =
        access['canEditRecords'] == true ||
        access['role'] == 'owner' ||
        access['role'] == 'editor';
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _bg,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 20,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              dog?['name'] as String? ?? 'PawPlan',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              _tabTitle(_tab),
              style: const TextStyle(fontSize: 13, color: _textMuted),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const ValueKey('dashboard-refresh-button'),
            onPressed: _busy ? null : _refreshShell,
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (_dogs.length > 1)
            PopupMenuButton<int>(
              key: const ValueKey('page-header-dog-switcher'),
              onSelected: (dogId) => _runBusy(() async {
                // 반려견을 바꾸면 이전 반려견의 기록이 섞이지 않도록 전체 대시보드 묶음을 다시 불러옵니다.
                setState(() => _selectedDogId = dogId);
                await _loadDashboard();
              }),
              itemBuilder: (context) => _dogs
                  .map(
                    (item) => PopupMenuItem<int>(
                      value: _asInt(item['id']),
                      child: Text(item['name'] as String? ?? '반려견'),
                    ),
                  )
                  .toList(),
              child: const Padding(
                padding: EdgeInsets.only(right: 16),
                child: Icon(Icons.expand_more_rounded),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Container(
              width: double.infinity,
              color: const Color(0xFFFFE5DE),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: _danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Expanded(
            child: switch (_tab) {
              // 오늘 탭은 가족 협업, 오늘 일정, 빠른 기록 진입점처럼 반복 방문 빈도가 높은 정보를 묶습니다.
              _DashboardTab.today => _TodayTab(
                dog: dog,
                dashboard: _dashboard,
                access: access,
                members: _members,
                activity: _activity,
                schedules: _schedules,
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onOpenProfile: _openDogEditor,
                onCreateSchedule: () => _openScheduleEditor(),
                onEditSchedule: (item) => _openScheduleEditor(existing: item),
                onSkipSchedule: _skipSchedule,
                onCompleteSchedule: _completeSchedule,
                onCreateHealthLog: () => _openHealthLogEditor(),
                onCreateExpense: () => _openExpenseEditor(),
                onCreateMedicalVisit: () => _openMedicalVisitEditor(),
              ),
              // 기록 탭은 건강 로그, 지출, 병원 방문처럼 시간순으로 쌓이는 원장을 편집합니다.
              _DashboardTab.records => _RecordsTab(
                healthLogs: _healthLogs,
                expenses: _expenses,
                visits: _medicalVisits,
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onEditHealth: (item) => _openHealthLogEditor(existing: item),
                onDeleteHealth: _deleteHealthLog,
                onEditExpense: (item) => _openExpenseEditor(existing: item),
                onDeleteExpense: _deleteExpense,
                onEditVisit: (item) => _openMedicalVisitEditor(existing: item),
                onDeleteVisit: _deleteMedicalVisit,
              ),
              // 건강 탭은 장기 상태를 설명하는 질환/복약 데이터를 관리해 리포트와 예측 근거를 보강합니다.
              _DashboardTab.health => _HealthTab(
                conditions: _conditions,
                medications: _medications,
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onCreateCondition: () => _openConditionEditor(),
                onEditCondition: (item) => _openConditionEditor(existing: item),
                onDeleteCondition: _deleteCondition,
                onCreateMedication: () => _openMedicationEditor(),
                onEditMedication: (item) =>
                    _openMedicationEditor(existing: item),
                onDeleteMedication: _deleteMedication,
              ),
              // 리포트 탭은 비용 예측과 병원 방문 리포트처럼 계산 결과를 확인하고 재생성하는 영역입니다.
              _DashboardTab.reports => _ReportsTab(
                forecast: _forecast,
                latestReport: _latestReport,
                visitReports: _visitReports,
                onRefresh: _refreshShell,
                onRecalculate: _recalculateForecast,
                onGenerate: _generateReport,
              ),
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        onDestinationSelected: (index) {
          // 탭 전환은 서버 요청 없이 로컬 캐시만 바꿔 보여줍니다.
          // 실제 새로고침은 상단 버튼이나 pull-to-refresh에서 명시적으로 수행합니다.
          setState(() => _tab = _DashboardTab.values[index]);
        },
        destinations: const [
          NavigationDestination(
            key: ValueKey('dashboard-tab-today'),
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: '오늘',
          ),
          NavigationDestination(
            key: ValueKey('dashboard-tab-records'),
            icon: Icon(Icons.event_note_outlined),
            selectedIcon: Icon(Icons.event_note_rounded),
            label: '기록',
          ),
          NavigationDestination(
            key: ValueKey('dashboard-tab-health-info'),
            icon: Icon(Icons.favorite_border_rounded),
            selectedIcon: Icon(Icons.favorite_rounded),
            label: '건강',
          ),
          NavigationDestination(
            key: ValueKey('dashboard-tab-reports'),
            icon: Icon(Icons.description_outlined),
            selectedIcon: Icon(Icons.description_rounded),
            label: '리포트',
          ),
        ],
      ),
    );
  }
}

// 로그인과 회원가입 양식을 한 화면에서 전환해 보여주는 인증 화면입니다.
// 실제 인증 로직은 루트 콜백으로 넘기고, 이 위젯은 입력값 수집과 모드 전환만 담당합니다.
class _AuthScreen extends StatefulWidget {
  // 인증 화면이 필요로 하는 진행 상태, 오류 메시지, 로그인/가입 콜백을 받습니다.
  // busy가 true면 버튼을 잠가 중복 요청이 나가지 않게 합니다.
  const _AuthScreen({
    required this.busy,
    required this.error,
    required this.onLogin,
    required this.onRegister,
  });

  final bool busy;
  final String? error;
  final Future<void> Function(String email, String password) onLogin;
  final Future<void> Function(String email, String password, String name)
  onRegister;

  @override
  // 인증 폼의 입력 컨트롤러와 가입/로그인 모드를 보관할 상태 객체를 생성합니다.
  // 위젯 자체는 불변 설정만 들고 실제 입력값은 _AuthScreenState가 관리합니다.
  State<_AuthScreen> createState() => _AuthScreenState();
}

// 로그인과 회원가입을 한 화면에서 처리합니다.
// 성공 시 토큰을 보안 저장소에 저장하고 루트가 반려견/대시보드 데이터를 다시 불러오게 합니다.
class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController(text: 'demo@pawplan.kr');
  final _password = TextEditingController(text: 'password123');
  final _name = TextEditingController();
  bool _registerMode = false;

  @override
  // 인증 폼에서 사용한 입력 컨트롤러를 정리합니다.
  // 화면이 사라진 뒤에도 TextEditingController가 메모리에 남지 않게 하는 필수 생명주기 처리입니다.
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  // 현재 모드에 맞춰 로그인 또는 회원가입 콜백을 호출합니다.
  // 실패 시 루트가 내려준 오류 메시지를 SnackBar로 보여주어 입력 화면 안에서 바로 피드백합니다.
  Future<void> _submit() async {
    try {
      if (_registerMode) {
        await widget.onRegister(
          _email.text.trim(),
          _password.text.trim(),
          _name.text.trim().isEmpty ? '보호자' : _name.text.trim(),
        );
      } else {
        await widget.onLogin(_email.text.trim(), _password.text.trim());
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(widget.error ?? '로그인에 실패했습니다.')));
    }
  }

  @override
  // 인증 화면의 전체 UI를 구성합니다.
  // 작은 화면에서도 스크롤 가능하도록 SafeArea, LayoutBuilder, SingleChildScrollView를 조합합니다.
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [_bg, Color(0xFFFFFBF8)],
                ),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - 48,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFE7DB),
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: const Icon(
                              Icons.pets_rounded,
                              size: 56,
                              color: _primary,
                            ),
                          ),
                          const SizedBox(height: 24),
                          const Text(
                            'PawPlan',
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _registerMode
                                ? '가족과 함께 반려견 기록을 시작하세요.'
                                : '매일의 건강 기록과 지출, 병원 기록을 한 곳에서 관리하세요.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 15,
                              height: 1.5,
                              color: _textMuted,
                            ),
                          ),
                          const SizedBox(height: 28),
                          _SectionCard(
                            child: Column(
                              children: [
                                if (_registerMode) ...[
                                  TextField(
                                    key: const ValueKey('auth-name-field'),
                                    controller: _name,
                                    textInputAction: TextInputAction.next,
                                    decoration: const InputDecoration(
                                      labelText: '이름',
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                TextField(
                                  key: const ValueKey('auth-email-field'),
                                  controller: _email,
                                  textInputAction: TextInputAction.next,
                                  decoration: const InputDecoration(
                                    labelText: '이메일',
                                  ),
                                ),
                                const SizedBox(height: 14),
                                TextField(
                                  key: const ValueKey('auth-password-field'),
                                  controller: _password,
                                  obscureText: true,
                                  decoration: const InputDecoration(
                                    labelText: '비밀번호',
                                  ),
                                ),
                                if (widget.error != null) ...[
                                  const SizedBox(height: 14),
                                  Text(
                                    widget.error!,
                                    style: const TextStyle(
                                      color: _danger,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 18),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    key: const ValueKey('auth-submit-button'),
                                    onPressed: widget.busy ? null : _submit,
                                    style: _primaryButtonStyle(),
                                    child: Text(_registerMode ? '회원가입' : '로그인'),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: widget.busy
                                      ? null
                                      : () {
                                          setState(
                                            () =>
                                                _registerMode = !_registerMode,
                                          );
                                        },
                                  child: Text(
                                    _registerMode
                                        ? '이미 계정이 있나요? 로그인'
                                        : '계정이 없나요? 회원가입',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// 첫 사용자가 반드시 반려견 한 마리를 등록하도록 안내하는 화면입니다.
// 등록이 끝나면 기본 돌봄 일정과 대시보드 데이터가 이어서 만들어지는 흐름을 전제로 합니다.
class _OnboardingScreen extends StatefulWidget {
  // 첫 반려견 등록에 필요한 입력 상태와 제출 콜백을 받습니다.
  // 이 화면은 최소 프로필만 받으며, 기본 케어 일정 생성은 서버 온보딩 API가 처리합니다.
  const _OnboardingScreen({
    required this.busy,
    required this.error,
    required this.onSubmit,
  });

  final bool busy;
  final String? error;
  final Future<void> Function({
    required JsonMap dog,
    required List<JsonMap> conditions,
  })
  onSubmit;

  @override
  // 온보딩 폼 입력값과 날짜 선택 상태를 관리할 State를 생성합니다.
  // 첫 반려견 등록 흐름은 이 상태 객체 안에서 입력값을 모아 루트 콜백으로 전달합니다.
  State<_OnboardingScreen> createState() => _OnboardingScreenState();
}

// 온보딩 입력값을 보관하고 날짜 선택기를 다루는 상태 클래스입니다.
// 제출 성공 후의 화면 전환은 루트 콜백이 담당하므로 여기서는 폼 데이터 구성에 집중합니다.
class _OnboardingScreenState extends State<_OnboardingScreen> {
  final _name = TextEditingController();
  final _breed = TextEditingController();
  final _birthDate = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime(2021, 4, 18)),
  );
  final _currentWeight = TextEditingController();

  @override
  // 온보딩 폼의 입력 컨트롤러를 해제합니다.
  // 등록 화면은 한 번만 지나가는 흐름이지만, 되돌아가거나 재생성될 수 있으므로 정리가 필요합니다.
  void dispose() {
    _name.dispose();
    _breed.dispose();
    _birthDate.dispose();
    _currentWeight.dispose();
    super.dispose();
  }

  // 생일 입력용 날짜 선택기를 열고 선택값을 yyyy-MM-dd 문자열로 저장합니다.
  // 서버와 비용 예측 엔진이 동일한 날짜 포맷을 기대하므로 화면에서 미리 정규화합니다.
  Future<void> _pickBirthDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_birthDate.text) ?? DateTime(2021, 4, 18),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    setState(() {
      _birthDate.text = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  // 온보딩 폼 값을 서버 payload 형태로 묶어 루트 제출 콜백에 전달합니다.
  // 아직 상세 질환 입력은 받지 않으므로 conditions는 빈 목록으로 시작합니다.
  Future<void> _submit() async {
    try {
      await widget.onSubmit(
        dog: {
          'name': _name.text.trim(),
          'breed': _breed.text.trim(),
          'birthDate': _birthDate.text.trim(),
          'sex': 'female',
          'neutered': true,
          'currentWeightKg': num.tryParse(_currentWeight.text.trim()),
          'targetWeightKg': num.tryParse(_currentWeight.text.trim()),
          'activityLevel': 'medium',
          'insuranceStatus': 'none',
          'notes': '',
        },
        conditions: const [],
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(widget.error ?? '온보딩에 실패했습니다.')));
    }
  }

  @override
  // 첫 반려견 등록 화면을 그립니다.
  // 핵심 입력만 보여주어 사용자가 빠르게 대시보드로 진입하도록 단순한 폼 구성을 유지합니다.
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '첫 반려견을 등록해볼까요?',
                          style: TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '기본 프로필만 입력하면 바로 대시보드로 이동합니다.',
                          style: TextStyle(fontSize: 15, color: _textMuted),
                        ),
                        const SizedBox(height: 24),
                        _SectionCard(
                          child: Column(
                            children: [
                              TextField(
                                controller: _name,
                                decoration: const InputDecoration(
                                  labelText: '이름',
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: _breed,
                                decoration: const InputDecoration(
                                  labelText: '견종',
                                ),
                              ),
                              const SizedBox(height: 14),
                              _DateTile(
                                label: '생일',
                                value: _birthDate.text,
                                onTap: _pickBirthDate,
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: _currentWeight,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: '현재 체중 (kg)',
                                ),
                              ),
                              if (widget.error != null) ...[
                                const SizedBox(height: 14),
                                Text(
                                  widget.error!,
                                  style: const TextStyle(
                                    color: _danger,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 18),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton(
                                  onPressed: widget.busy ? null : _submit,
                                  style: _primaryButtonStyle(),
                                  child: const Text('시작하기'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// 오늘 탭은 당장 해야 할 일정, 가족 협업 상태, 최근 기록 요약을 빠르게 보여주는 홈 화면입니다.
// 사용자가 가장 자주 들어오는 화면이므로 편집 진입점과 상태 요약을 모두 여기에서 연결합니다.
class _TodayTab extends StatelessWidget {
  // 오늘 탭이 표시할 대시보드 요약, 협업 정보, 일정 목록, 작업 콜백을 받습니다.
  // 이 생성자는 탭을 순수 표시 컴포넌트로 유지해 루트 상태 변경 로직과 UI 렌더링을 분리합니다.
  const _TodayTab({
    required this.dog,
    required this.dashboard,
    required this.access,
    required this.members,
    required this.activity,
    required this.schedules,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onOpenProfile,
    required this.onCreateSchedule,
    required this.onEditSchedule,
    required this.onSkipSchedule,
    required this.onCompleteSchedule,
    required this.onCreateHealthLog,
    required this.onCreateExpense,
    required this.onCreateMedicalVisit,
  });

  final JsonMap? dog;
  final JsonMap? dashboard;
  final JsonMap access;
  final List<JsonMap> members;
  final List<JsonMap> activity;
  final List<JsonMap> schedules;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onOpenProfile;
  final Future<void> Function() onCreateSchedule;
  final Future<void> Function(JsonMap item) onEditSchedule;
  final Future<void> Function(int scheduleId) onSkipSchedule;
  final Future<void> Function(int scheduleId) onCompleteSchedule;
  final Future<void> Function() onCreateHealthLog;
  final Future<void> Function() onCreateExpense;
  final Future<void> Function() onCreateMedicalVisit;

  @override
  // 오늘 탭의 카드 묶음을 구성합니다.
  // 오늘 일정, 가족 협업 상태, 빠른 기록 버튼을 같은 스크롤 영역에 배치해 주요 작업 접근성을 높입니다.
  Widget build(BuildContext context) {
    // dashboard가 오늘 일정만 별도로 내려주면 그 값을 우선 사용하고,
    // 없을 때는 전체 일정 목록을 fallback으로 써서 테스트/초기 응답에서도 화면이 비지 않게 합니다.
    final todaySchedules =
        (dashboard?['todaySchedules'] as List<dynamic>?)?.cast<JsonMap>() ??
        schedules;

    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _HeroCard(dog: dog, onOpenProfile: onOpenProfile),
              const SizedBox(height: 16),
              // 협업 패널은 멤버, 담당 일정, 활동 피드를 한곳에 묶어 가족 단위 관리 상태를 보여줍니다.
              // 민감 기록 숨김 건수도 dashboard에서 받은 값만 노출해 권한 판단이 클라이언트에 새지 않게 합니다.
              _FamilyCollaborationPanel(
                access: access,
                members: members,
                schedules: todaySchedules,
                activity: activity,
                hiddenSensitiveCounts:
                    (dashboard?['collaboration']
                            as JsonMap?)?['hiddenSensitiveCounts']
                        as JsonMap?,
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '빠른 기록',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    // viewer는 기록 버튼 대신 권한 안내를 보여주어 서버에서 거절될 작업을 시작하지 않게 합니다.
                    if (!canEditRecords)
                      const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 기록 수정은 owner/editor만 가능합니다.',
                      )
                    else
                      // 편집 가능한 사용자는 가장 자주 쓰는 네 가지 기록 진입점을 한 줄 버튼 묶음으로 제공합니다.
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _ActionPill(
                            key: const ValueKey('today-create-health'),
                            label: '건강 기록',
                            icon: Icons.favorite_rounded,
                            color: _health,
                            onTap: onCreateHealthLog,
                          ),
                          _ActionPill(
                            key: const ValueKey('today-create-expense'),
                            label: '지출 기록',
                            icon: Icons.payments_outlined,
                            color: _expense,
                            onTap: onCreateExpense,
                          ),
                          _ActionPill(
                            key: const ValueKey('today-create-visit'),
                            label: '병원 기록',
                            icon: Icons.local_hospital_outlined,
                            color: _hospital,
                            onTap: onCreateMedicalVisit,
                          ),
                          _ActionPill(
                            key: const ValueKey('schedule-create-open'),
                            label: '일정 추가',
                            icon: Icons.add_task_rounded,
                            color: _primarySoft,
                            onTap: onCreateSchedule,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '케어 플랜',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _CarePlanOverview(schedules: todaySchedules),
                    const SizedBox(height: 14),
                    // 일정이 없으면 빈 카드만 보이지 않도록 안정 상태 메시지를 보여줍니다.
                    // 일정이 있으면 각 카드의 완료/건너뛰기 동작이 서버 상태 변경 후 대시보드를 다시 불러옵니다.
                    if (todaySchedules.isEmpty)
                      const Text(
                        '예정된 일정이 없어요.',
                        style: TextStyle(color: _textMuted),
                      )
                    else
                      ...todaySchedules.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _ScheduleCard(
                            item: item,
                            canEdit: canEditRecords,
                            onEdit: () => onEditSchedule(item),
                            onSkip: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onSkipSchedule(id);
                              return Future<void>.value();
                            },
                            onComplete: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onCompleteSchedule(id);
                              return Future<void>.value();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

// 기록 탭은 건강 로그, 비용, 병원 방문 기록을 한곳에서 확인하고 새 기록을 추가하는 작업 화면입니다.
// 기록 종류마다 편집 화면이 다르지만 선택된 반려견과 권한 상태는 루트에서 공통으로 내려받습니다.
class _RecordsTab extends StatelessWidget {
  // 기록 탭에 필요한 세 종류의 기록 목록과 편집/삭제 콜백을 받습니다.
  // 권한 값은 카드별 메뉴 노출 여부를 결정해 viewer가 수정 동작을 시작하지 못하게 합니다.
  const _RecordsTab({
    required this.healthLogs,
    required this.expenses,
    required this.visits,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onEditHealth,
    required this.onDeleteHealth,
    required this.onEditExpense,
    required this.onDeleteExpense,
    required this.onEditVisit,
    required this.onDeleteVisit,
  });

  final List<JsonMap> healthLogs;
  final List<JsonMap> expenses;
  final List<JsonMap> visits;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function(JsonMap item) onEditHealth;
  final Future<void> Function(int id) onDeleteHealth;
  final Future<void> Function(JsonMap item) onEditExpense;
  final Future<void> Function(int id) onDeleteExpense;
  final Future<void> Function(JsonMap item) onEditVisit;
  final Future<void> Function(int id) onDeleteVisit;

  @override
  // 건강 로그, 지출, 병원 방문 기록을 섹션별 카드 목록으로 렌더링합니다.
  // 각 카드의 메뉴 콜백은 id를 안전하게 꺼낸 뒤 루트의 수정/삭제 함수로 위임합니다.
  Widget build(BuildContext context) {
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              // 건강 로그는 증상, 체중, 메모처럼 방문 리포트 질문 생성에 직접 쓰이는 기록입니다.
              // 카드 subtitle은 메모와 날짜를 함께 보여줘 같은 제목의 기록도 구분되게 합니다.
              _RecordsSection(
                title: '건강 로그',
                children: healthLogs.isEmpty
                    ? const [_EmptyLine('건강 로그가 아직 없습니다.')]
                    : healthLogs
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['title'] as String? ?? '건강 기록',
                              subtitle: [
                                if ((item['memo'] as String?)?.isNotEmpty ??
                                    false)
                                  item['memo'] as String,
                                _formatDate(item['recordedAt'] as String?),
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.favorite_rounded,
                              color: _health,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'health-log-menu-${item['id']}',
                              ),
                              onEdit: () => onEditHealth(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteHealth(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
              const SizedBox(height: 16),
              // 지출 목록은 비용 예측의 실제 지출 근거가 됩니다.
              // 금액과 날짜를 항상 함께 보여줘 월별 패턴을 사용자가 빠르게 파악하게 합니다.
              _RecordsSection(
                title: '지출',
                children: expenses.isEmpty
                    ? const [_EmptyLine('지출 기록이 아직 없습니다.')]
                    : expenses
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['vendorName'] as String? ?? '지출',
                              subtitle:
                                  '${_won(item['amount'])} · ${_formatDate(item['expenseDate'] as String?)}',
                              icon: Icons.payments_outlined,
                              color: _expense,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey('expense-menu-${item['id']}'),
                              onEdit: () => onEditExpense(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteExpense(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
              const SizedBox(height: 16),
              // 병원 방문 기록은 건강 리포트와 비용 예측 양쪽에 영향을 주는 핵심 이벤트입니다.
              // 증상이 비어 있으면 날짜만 남기고, 편집 화면에서 진단/처치 내용을 보강할 수 있습니다.
              _RecordsSection(
                title: '병원 방문',
                children: visits.isEmpty
                    ? const [_EmptyLine('병원 방문 기록이 아직 없습니다.')]
                    : visits
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['hospitalName'] as String? ?? '병원 기록',
                              subtitle: [
                                item['symptoms'] as String? ?? '',
                                _formatDate(item['visitDate'] as String?),
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.local_hospital_outlined,
                              color: _hospital,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'medical-visit-menu-${item['id']}',
                              ),
                              onEdit: () => onEditVisit(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteVisit(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

// 건강 탭은 장기적으로 누적되는 질환과 복약 정보를 다룹니다.
// 단기 일정과 달리 병력 관리에 가까우므로 별도 편집 시트로 세부 정보를 입력받습니다.
class _HealthTab extends StatelessWidget {
  // 건강 정보 탭에 필요한 질환/복약 목록과 생성, 수정, 삭제 콜백을 받습니다.
  // 민감 기록과 협업 권한은 서버 응답의 collaboration 메타와 canEditRecords 값으로 표시됩니다.
  const _HealthTab({
    required this.conditions,
    required this.medications,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onCreateCondition,
    required this.onEditCondition,
    required this.onDeleteCondition,
    required this.onCreateMedication,
    required this.onEditMedication,
    required this.onDeleteMedication,
  });

  final List<JsonMap> conditions;
  final List<JsonMap> medications;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onCreateCondition;
  final Future<void> Function(JsonMap item) onEditCondition;
  final Future<void> Function(int id) onDeleteCondition;
  final Future<void> Function() onCreateMedication;
  final Future<void> Function(JsonMap item) onEditMedication;
  final Future<void> Function(int id) onDeleteMedication;

  @override
  // 질환과 복약 정보를 별도 섹션으로 그립니다.
  // 편집 권한이 없으면 생성 버튼 대신 읽기 전용 안내를 보여주어 권한 제한을 화면에서 명확히 합니다.
  Widget build(BuildContext context) {
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _SectionCard(
                child: canEditRecords
                    // 편집 가능 사용자는 질환과 복약을 빠르게 추가할 수 있습니다.
                    // viewer는 서버 권한과 같은 안내를 보게 해 화면에서 가능한 작업 범위를 명확히 합니다.
                    ? Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _ActionPill(
                            key: const ValueKey('condition-create-open'),
                            label: '질환 추가',
                            icon: Icons.add_chart_rounded,
                            color: _primarySoft,
                            onTap: onCreateCondition,
                          ),
                          _ActionPill(
                            key: const ValueKey('medication-create-open'),
                            label: '복약 추가',
                            icon: Icons.medication_outlined,
                            color: _health,
                            onTap: onCreateMedication,
                          ),
                        ],
                      )
                    : const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 건강 정보 수정은 owner/editor만 가능합니다.',
                      ),
              ),
              const SizedBox(height: 16),
              // 질환 목록은 현재 관리 중인 건강 이슈를 장기 상태로 보여줍니다.
              // 상태/메모가 비용 예측 리스크와 방문 질문에 쓰이므로 카드에서도 함께 노출합니다.
              _RecordsSection(
                title: '질환 관리',
                children: conditions.isEmpty
                    ? const [_EmptyLine('등록된 질환 정보가 없습니다.')]
                    : conditions
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['conditionName'] as String? ?? '질환',
                              subtitle: [
                                _conditionTypeLabel(
                                  item['conditionType'] as String?,
                                ),
                                item['notes'] as String? ?? '',
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.favorite_outline_rounded,
                              color: _primarySoft,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey('condition-menu-${item['id']}'),
                              onEdit: () => onEditCondition(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteCondition(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
              const SizedBox(height: 16),
              // 복약 목록은 용량과 주기를 우선 보여줘 병원 상담 전에 누락을 쉽게 발견하게 합니다.
              // 활성 복약이 바뀌면 방문 리포트 질문과 예측 리스크가 함께 달라집니다.
              _RecordsSection(
                title: '복약 관리',
                children: medications.isEmpty
                    ? const [_EmptyLine('등록된 복약 정보가 없습니다.')]
                    : medications
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['medicationName'] as String? ?? '복약',
                              subtitle: [
                                item['dosage'] as String? ?? '',
                                item['frequencyText'] as String? ?? '',
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.medication_outlined,
                              color: _secondary,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'medication-menu-${item['id']}',
                              ),
                              onEdit: () => onEditMedication(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteMedication(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

// 리포트 탭은 병원 방문 리포트와 비용 예측처럼 계산된 결과를 보여주는 화면입니다.
// 사용자의 원본 기록을 바탕으로 만든 설명이므로 데이터가 부족한 상태도 함께 표시합니다.
class _ReportsTab extends StatelessWidget {
  // 비용 예측, 최신 방문 리포트, 리포트 이력과 재계산/생성 콜백을 받습니다.
  // 보고서 탭은 서버 계산 결과를 설명 카드 형태로 보여주는 읽기 중심 화면입니다.
  const _ReportsTab({
    required this.forecast,
    required this.latestReport,
    required this.visitReports,
    required this.onRefresh,
    required this.onRecalculate,
    required this.onGenerate,
  });

  final JsonMap? forecast;
  final JsonMap? latestReport;
  final List<JsonMap> visitReports;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onRecalculate;
  final Future<void> Function() onGenerate;

  @override
  // 비용 예측 요약, 방문 리포트, 예측 설명을 하나의 리포트 화면으로 구성합니다.
  // 값이 아직 없을 때도 빈 상태 문구가 보이도록 null 허용 데이터를 단계적으로 꺼냅니다.
  Widget build(BuildContext context) {
    // 최신 예측 응답은 basic/caution/highRisk 묶음으로 오지만,
    // 모바일 첫 화면은 사용자가 가장 이해하기 쉬운 basic 시나리오를 중심으로 요약합니다.
    final basic = forecast?['basic'] as JsonMap?;
    final explanation = basic?['explanation'] as JsonMap?;
    final insights = _jsonMapList(explanation?['insights']);
    // 방문 리포트는 summary/share 블록을 분리해 카드 요약과 공유 상태를 독립적으로 렌더링합니다.
    final reportSummary = latestReport?['summary'] as JsonMap?;
    final reportShare = latestReport?['share'] as JsonMap?;
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '비용 예측',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('forecast-recalculate-button'),
                          onPressed: onRecalculate,
                          icon: const Icon(Icons.calculate_outlined),
                          label: const Text('재계산'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // 월/반년/연 단위 수치를 나란히 보여줘 비용 감각을 빠르게 비교하게 합니다.
                    // 값이 아직 없으면 _won 헬퍼가 빈 상태를 안전하게 표시합니다.
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _StatChip(
                          label: '월 예측',
                          value: _won(basic?['monthlyEstimate']),
                        ),
                        _StatChip(
                          label: '6개월',
                          value: _won(basic?['sixMonthEstimate']),
                        ),
                        _StatChip(
                          label: '1년 예측',
                          value: _won(basic?['yearlyEstimate']),
                        ),
                      ],
                    ),
                    if (basic != null) ...[
                      const SizedBox(height: 16),
                      // breakdown은 서버 계산의 핵심 세 축을 그대로 보여주는 간단한 검산 영역입니다.
                      // 상세 근거는 아래 explanation 카드에서 더 길게 펼쳐집니다.
                      _ForecastBreakdownList(
                        entries: [
                          _ForecastBreakdownEntry(
                            label: '고정비',
                            value: _won(
                              (basic['breakdown'] as JsonMap?)?['fixedCost'],
                            ),
                          ),
                          _ForecastBreakdownEntry(
                            label: '예방관리비',
                            value: _won(
                              (basic['breakdown']
                                  as JsonMap?)?['plannedCareCost'],
                            ),
                          ),
                          _ForecastBreakdownEntry(
                            label: '돌발진료 예비비',
                            value: _won(
                              (basic['breakdown']
                                  as JsonMap?)?['riskAdjustedCost'],
                            ),
                          ),
                        ],
                      ),
                      if (insights.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          '핵심 인사이트',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        // insight는 예측 수치를 사용자가 바로 행동으로 옮길 수 있게 짧은 문장으로 요약합니다.
                        _ForecastInsightList(insights: insights),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '방문 리포트',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        FilledButton.tonal(
                          key: const ValueKey('report-generate-button'),
                          onPressed: onGenerate,
                          child: const Text('새 리포트 생성'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    // 아직 생성된 리포트가 없으면 빈 상태 안내만 보여주고,
                    // 생성된 리포트가 있으면 최신 리포트 하나를 자세히 펼쳐 보여줍니다.
                    if (latestReport == null)
                      const Text(
                        '아직 생성된 리포트가 없습니다.',
                        style: TextStyle(color: _textMuted),
                      )
                    else ...[
                      Text(
                        latestReport?['title'] as String? ?? '최근 리포트',
                        key: const ValueKey('report-open-detail'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _VisitReportSummaryCard(
                        report: latestReport!,
                        summary: reportSummary,
                        share: reportShare,
                      ),
                    ],
                    if (visitReports.isNotEmpty) ...[
                      const Divider(height: 28),
                      const Text(
                        '이전 리포트',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      // 과거 리포트는 최신 리포트와 혼동되지 않도록 제목만 압축해서 최근 5건까지 표시합니다.
                      ...visitReports
                          .take(5)
                          .map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                item['title'] as String? ?? '리포트',
                                style: const TextStyle(color: _textMuted),
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
              if (explanation != null) ...[
                const SizedBox(height: 16),
                // explanation은 서버가 남긴 계산 근거 JSON을 사람이 읽을 수 있는 카드로 변환합니다.
                // 사용자가 예측 금액만 보지 않고 어떤 입력이 영향을 줬는지 확인하는 영역입니다.
                _SectionCard(
                  child: _ForecastExplanationCard(
                    explanation: explanation,
                    forecast: basic,
                  ),
                ),
              ],
            ]),
          ),
        ),
      ],
    );
  }
}

// 반려견 프로필 편집 화면입니다.
// 이름, 생일, 품종, 체중처럼 다른 예측과 일정 생성의 기준이 되는 정보를 수정합니다.
class _DogEditorScreen extends StatefulWidget {
  // 기존 반려견 데이터와 저장 콜백을 받아 프로필 편집 화면을 만듭니다.
  // 저장 콜백은 루트가 API 호출과 대시보드 새로고침까지 이어서 처리합니다.
  const _DogEditorScreen({required this.dog, required this.onSave});

  final JsonMap dog;
  final Future<void> Function(JsonMap payload, {Uint8List? avatarBytes}) onSave;

  @override
  // 반려견 프로필 입력 컨트롤러를 관리할 편집 상태 객체를 생성합니다.
  // 기존 JSON 값을 TextField에 채우는 작업은 State의 initState에서 수행합니다.
  State<_DogEditorScreen> createState() => _DogEditorScreenState();
}

// 반려견 프로필 편집 입력값을 관리하는 상태 클래스입니다.
// 서버 JSON 값을 TextField용 문자열로 변환하고 저장 시 다시 API payload로 묶습니다.
class _DogEditorScreenState extends State<_DogEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _currentWeight;
  late final TextEditingController _breed;
  late final TextEditingController _notes;

  @override
  // 기존 반려견 JSON 값을 입력 컨트롤러로 옮깁니다.
  // null 값은 빈 문자열로 바꿔 TextField가 안전하게 초기화되도록 합니다.
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.dog['name'] as String? ?? '');
    _currentWeight = TextEditingController(
      text: _asNum(widget.dog['currentWeightKg'])?.toString() ?? '',
    );
    _breed = TextEditingController(text: widget.dog['breed'] as String? ?? '');
    _notes = TextEditingController(text: widget.dog['notes'] as String? ?? '');
  }

  @override
  // TextEditingController는 위젯 수명과 함께 직접 해제해야 합니다.
  // 편집 화면을 여러 번 열어도 컨트롤러가 메모리에 남지 않게 정리합니다.
  void dispose() {
    _name.dispose();
    _currentWeight.dispose();
    _breed.dispose();
    _notes.dispose();
    super.dispose();
  }

  // 반려견 프로필 폼을 서버 PATCH payload로 변환해 저장합니다.
  // 화면에서 직접 바꾸지 않는 생일, 성별, 목표 체중 같은 값은 기존 dog JSON을 유지합니다.
  Future<void> _save() async {
    try {
      // 편집 화면에는 일부 필드만 노출되므로, 숨겨진 필드는 기존 값을 그대로 payload에 실어 보냅니다.
      // 체중은 숫자로 파싱되지 않으면 null로 보내 서버 검증과 기본값 처리에 맡깁니다.
      await widget.onSave({
        'name': _name.text.trim(),
        'breed': _breed.text.trim(),
        'birthDate': _dateInput(widget.dog['birthDate'] as String?) ?? '',
        'sex': widget.dog['sex'] as String? ?? 'female',
        'neutered': widget.dog['neutered'] ?? true,
        'currentWeightKg': num.tryParse(_currentWeight.text.trim()),
        'targetWeightKg':
            _asNum(widget.dog['targetWeightKg']) ??
            num.tryParse(_currentWeight.text.trim()),
        'activityLevel': widget.dog['activityLevel'] as String? ?? 'medium',
        'insuranceStatus': widget.dog['insuranceStatus'] as String? ?? 'none',
        'notes': _notes.text.trim(),
      });
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 프로필 편집 UI를 구성합니다.
  // 핵심 예측 입력인 이름, 체중, 품종, 메모만 빠르게 수정할 수 있도록 좁은 폼으로 유지합니다.
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: '프로필 수정',
      child: Column(
        children: [
          TextField(
            key: const ValueKey('dog-editor-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: '이름'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('dog-editor-current-weight'),
            controller: _currentWeight,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '현재 체중 (kg)'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _breed,
            decoration: const InputDecoration(labelText: '견종'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _notes,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '메모'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('dog-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 돌봄 일정 편집 화면입니다.
// 일정 타입, 우선순위, 담당 가족 구성원, 민감 기록 여부를 함께 다뤄 협업 화면과 연결됩니다.
class _ScheduleEditorScreen extends StatefulWidget {
  // 새 일정 또는 기존 일정 편집에 필요한 초기값과 저장 콜백을 받습니다.
  // existing이 null이면 생성 모드, 값이 있으면 수정 모드로 제목과 기본값을 바꿉니다.
  const _ScheduleEditorScreen({
    required this.existing,
    required this.members,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final List<JsonMap> members;
  final Future<void> Function({
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    int? repeatCycleDays,
    int? assignedToUserId,
  })
  onCreate;
  final Future<void> Function({
    required int scheduleId,
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    required bool reminderEnabled,
    int? repeatCycleDays,
    int? assignedToUserId,
  })
  onUpdate;

  @override
  // 일정 편집 폼의 컨트롤러와 선택값을 관리할 상태 객체를 생성합니다.
  // 생성/수정 모드 구분은 existing 값이 있는지에 따라 State 안에서 결정합니다.
  State<_ScheduleEditorScreen> createState() => _ScheduleEditorScreenState();
}

// 케어 일정 편집 폼의 입력값과 날짜 선택 상태를 관리합니다.
// 반복 주기와 담당자처럼 선택값이 많은 필드를 서버 payload로 정규화하는 책임도 가집니다.
class _ScheduleEditorScreenState extends State<_ScheduleEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _dueDate;
  late final TextEditingController _repeatCycleDays;
  String _scheduleType = 'medication';
  String _priority = 'medium';
  int? _assignedToUserId;
  bool _reminderEnabled = true;

  @override
  // 생성/수정 모드 공통 초기화입니다.
  // existing이 있으면 기존 일정 값을 채우고, 없으면 오늘 날짜와 기본 타입으로 새 일정을 준비합니다.
  void initState() {
    super.initState();
    _title = TextEditingController(
      text: widget.existing?['title'] as String? ?? '',
    );
    _description = TextEditingController(
      text: widget.existing?['description'] as String? ?? '',
    );
    _dueDate = TextEditingController(
      text:
          _dateInput(widget.existing?['dueDate'] as String?) ??
          DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    final existingType = widget.existing?['scheduleType'] as String?;
    _scheduleType =
        existingType != null && _scheduleTypeLabels.containsKey(existingType)
        ? existingType
        : 'medication';
    _repeatCycleDays = TextEditingController(
      text: _asInt(widget.existing?['repeatCycleDays'])?.toString() ?? '',
    );
    _priority = widget.existing?['priority'] as String? ?? 'medium';
    _assignedToUserId =
        _asInt(widget.existing?['assignedToUserId']) ??
        _asInt(
          (widget.existing?['carePlan'] as JsonMap?)?['responsibleUserId'],
        );
    _reminderEnabled = widget.existing?['reminderEnabled'] != false;
  }

  @override
  // 일정 편집에 사용한 컨트롤러를 정리합니다.
  // Dropdown과 Switch 상태는 프레임워크가 관리하지만 TextEditingController는 직접 dispose가 필요합니다.
  void dispose() {
    _title.dispose();
    _description.dispose();
    _dueDate.dispose();
    _repeatCycleDays.dispose();
    super.dispose();
  }

  // 일정 예정일을 날짜 선택기로 고릅니다.
  // 사용자가 고른 날짜는 서버와 테스트가 다루기 쉬운 yyyy-MM-dd 문자열로 저장합니다.
  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_dueDate.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked == null) return;
    setState(() {
      _dueDate.text = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  // 일정 폼을 생성 또는 수정 API로 전달합니다.
  // 반복 주기는 빈 값이면 null로 보내 반복 없음으로 처리하고, 기존 일정이면 알림 설정도 함께 저장합니다.
  Future<void> _save() async {
    try {
      final repeatCycleDays = int.tryParse(_repeatCycleDays.text.trim());
      if (widget.existing == null) {
        // 새 일정은 선택된 담당자와 반복 주기를 그대로 서버에 보내 다음 회차 생성 규칙의 기준으로 삼습니다.
        await widget.onCreate(
          scheduleType: _scheduleType,
          title: _title.text.trim(),
          dueDate: _dueDate.text.trim(),
          description: _description.text.trim(),
          priority: _priority,
          repeatCycleDays: repeatCycleDays,
          assignedToUserId: _assignedToUserId,
        );
      } else {
        final id = _asInt(widget.existing?['id']);
        if (id != null) {
          // 수정 모드에서는 알림 활성화 상태까지 함께 저장해 로컬 알림 동기화 기준이 서버와 맞게 합니다.
          await widget.onUpdate(
            scheduleId: id,
            scheduleType: _scheduleType,
            title: _title.text.trim(),
            dueDate: _dueDate.text.trim(),
            description: _description.text.trim(),
            priority: _priority,
            reminderEnabled: _reminderEnabled,
            repeatCycleDays: repeatCycleDays,
            assignedToUserId: _assignedToUserId,
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 일정 입력 화면을 구성합니다.
  // 타입, 담당자, 우선순위, 알림 여부를 한 화면에 둬 가족 협업 설정을 빠뜨리지 않게 합니다.
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: widget.existing == null ? '일정 추가' : '일정 수정',
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('schedule-editor-type'),
            initialValue: _scheduleTypeLabels.containsKey(_scheduleType)
                ? _scheduleType
                : 'custom',
            decoration: const InputDecoration(labelText: '일정 종류'),
            items: _scheduleTypeLabels.entries
                .map(
                  (entry) => DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
                )
                .toList(),
            onChanged: (value) =>
                setState(() => _scheduleType = value ?? _scheduleType),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('schedule-editor-title'),
            controller: _title,
            decoration: const InputDecoration(labelText: '제목'),
          ),
          const SizedBox(height: 14),
          _DateTile(
            key: const ValueKey('schedule-editor-due-date'),
            label: '예정일',
            value: _dueDate.text,
            onTap: _pickDate,
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('schedule-editor-description'),
            controller: _description,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '설명'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('schedule-editor-repeat'),
            controller: _repeatCycleDays,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '반복 주기(일)',
              hintText: '반복하지 않으면 비워두세요',
            ),
          ),
          const SizedBox(height: 14),
          if (widget.members.isNotEmpty) ...[
            DropdownButtonFormField<int>(
              key: const ValueKey('schedule-editor-assignee'),
              initialValue:
                  widget.members.any(
                    (member) => _asInt(member['userId']) == _assignedToUserId,
                  )
                  ? _assignedToUserId
                  : null,
              decoration: const InputDecoration(labelText: '담당 보호자'),
              hint: const Text('작성자에게 자동 배정'),
              items: widget.members
                  .map(
                    (member) => DropdownMenuItem<int>(
                      value: _asInt(member['userId']),
                      child: Text(_memberLabel(member)),
                    ),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _assignedToUserId = value),
            ),
            const SizedBox(height: 14),
          ],
          DropdownButtonFormField<String>(
            initialValue: _priority,
            decoration: const InputDecoration(labelText: '우선순위'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('낮음')),
              DropdownMenuItem(value: 'medium', child: Text('보통')),
              DropdownMenuItem(value: 'high', child: Text('높음')),
            ],
            onChanged: (value) =>
                setState(() => _priority = value ?? _priority),
          ),
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _reminderEnabled,
            onChanged: (value) => setState(() => _reminderEnabled = value),
            title: const Text('리마인더 사용'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('schedule-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 건강 로그 입력 화면입니다.
// 체중, 컨디션, 메모 같은 짧은 관찰 기록을 저장해 비용 예측과 방문 리포트의 근거로 사용합니다.
class _HealthLogEditorScreen extends StatefulWidget {
  // 건강 로그 생성 또는 수정에 필요한 기존 값과 저장 콜백을 받습니다.
  // existing이 없으면 빠른 기록 생성 화면으로, 있으면 선택한 기록의 편집 화면으로 동작합니다.
  const _HealthLogEditorScreen({
    required this.existing,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final Future<void> Function({
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive,
  })
  onCreate;
  final Future<void> Function({
    required int logId,
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive,
  })
  onUpdate;

  @override
  // 건강 로그 편집 상태 객체를 생성합니다.
  // 민감 기록 스위치와 값 입력 컨트롤러는 _HealthLogEditorScreenState가 보관합니다.
  State<_HealthLogEditorScreen> createState() => _HealthLogEditorScreenState();
}

// 건강 로그 편집 화면의 입력 컨트롤러와 민감 기록 스위치 상태를 관리합니다.
// 숫자 값과 단위는 선택 입력이라 저장 시 비어 있으면 null로 넘깁니다.
class _HealthLogEditorScreenState extends State<_HealthLogEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _value;
  late final TextEditingController _memo;
  bool _isSensitive = false;

  @override
  // 기존 건강 로그가 있으면 입력값과 민감 여부를 폼 상태로 복원합니다.
  // collaboration 블록에도 민감 여부가 들어오므로 원본 필드와 함께 확인합니다.
  void initState() {
    super.initState();
    _title = TextEditingController(
      text: widget.existing?['title'] as String? ?? '',
    );
    _value = TextEditingController(
      text: _asNum(widget.existing?['valueNumeric'])?.toString() ?? '',
    );
    _memo = TextEditingController(
      text: widget.existing?['memo'] as String? ?? '',
    );
    _isSensitive =
        widget.existing?['isSensitive'] == true ||
        (widget.existing?['collaboration'] as JsonMap?)?['isSensitive'] == true;
  }

  @override
  // 건강 로그 입력 컨트롤러를 해제합니다.
  // 짧은 폼이라도 반복해서 열리는 편집 화면에서는 dispose 누락이 누적될 수 있습니다.
  void dispose() {
    _title.dispose();
    _value.dispose();
    _memo.dispose();
    super.dispose();
  }

  // 건강 로그를 생성 또는 수정합니다.
  // 새 기록 저장 후에는 사용자가 저장 성공을 인지하도록 공통 완료 다이얼로그를 보여줍니다.
  Future<void> _save() async {
    try {
      if (widget.existing == null) {
        // MVP의 빠른 건강 기록은 증상 로그를 기본 타입으로 만들고,
        // 선택 숫자값은 체중/수치 메모처럼 확장 가능한 valueNumeric 슬롯에 넣습니다.
        await widget.onCreate(
          logType: 'symptom',
          title: _title.text.trim(),
          memo: _memo.text.trim(),
          valueNumeric: num.tryParse(_value.text.trim()),
          valueUnit: '회',
          isSensitive: _isSensitive,
        );
        if (!mounted) return;
        await _showRecordSavedDialog(context);
        if (!mounted) return;
        Navigator.of(context).pop();
        return;
      }

      final id = _asInt(widget.existing?['id']);
      if (id != null) {
        // 수정 모드에서는 기존 logType과 valueUnit을 보존해 다른 유형의 로그를 증상 로그로 덮어쓰지 않습니다.
        await widget.onUpdate(
          logId: id,
          logType: widget.existing?['logType'] as String? ?? 'symptom',
          title: _title.text.trim(),
          memo: _memo.text.trim(),
          valueNumeric: num.tryParse(_value.text.trim()),
          valueUnit: widget.existing?['valueUnit'] as String? ?? '회',
          isSensitive: _isSensitive,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 건강 로그 폼을 렌더링합니다.
  // 값, 메모, 민감 스위치를 함께 두어 관찰 기록과 공개 범위를 같은 맥락에서 입력하게 합니다.
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: widget.existing == null ? '건강 기록 추가' : '건강 기록 수정',
      child: Column(
        children: [
          TextField(
            key: const ValueKey('health-editor-title'),
            controller: _title,
            decoration: const InputDecoration(labelText: '제목'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('health-editor-value'),
            controller: _value,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '수치'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('health-editor-memo'),
            controller: _memo,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '메모'),
          ),
          const SizedBox(height: 14),
          _SensitiveSwitch(
            value: _isSensitive,
            onChanged: (value) => setState(() => _isSensitive = value),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('health-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 비용 기록 입력 화면입니다.
// 카테고리와 금액이 비용 예측 엔진의 학습 데이터처럼 쓰이므로 선택값을 API 코드와 맞춰 보냅니다.
class _ExpenseEditorScreen extends StatefulWidget {
  // 지출 기록 생성 또는 수정에 필요한 기존 값과 저장 콜백을 받습니다.
  // 생성과 수정 화면이 같은 폼을 공유해 카테고리와 금액 처리 방식을 일관되게 유지합니다.
  const _ExpenseEditorScreen({
    required this.existing,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final Future<void> Function({
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive,
  })
  onCreate;
  final Future<void> Function({
    required int expenseId,
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive,
  })
  onUpdate;

  @override
  // 지출 편집 상태 객체를 생성합니다.
  // 금액 검증과 카테고리 선택 상태는 _ExpenseEditorScreenState가 담당합니다.
  State<_ExpenseEditorScreen> createState() => _ExpenseEditorScreenState();
}

// 지출 편집 화면의 금액, 거래처, 메모, 카테고리, 민감 기록 상태를 관리합니다.
// 저장 시 금액을 숫자로 검증해 서버에 잘못된 비용 값이 전달되지 않게 합니다.
class _ExpenseEditorScreenState extends State<_ExpenseEditorScreen> {
  late final TextEditingController _amount;
  late final TextEditingController _vendor;
  late final TextEditingController _memo;
  late String _category;
  bool _isSensitive = false;

  @override
  // 기존 비용 기록이 있으면 금액, 거래처, 메모, 카테고리, 민감 여부를 폼에 채웁니다.
  // 알 수 없는 카테고리는 첫 번째 기본 카테고리로 낮춰 드롭다운 오류를 막습니다.
  void initState() {
    super.initState();
    final existingCategory = widget.existing?['expenseCategory'] as String?;
    _category =
        existingCategory != null &&
            _expenseCategoryLabels.containsKey(existingCategory)
        ? existingCategory
        : _expenseCategoryLabels.keys.first;
    _amount = TextEditingController(
      text: _asNum(widget.existing?['amount'])?.round().toString() ?? '',
    );
    _vendor = TextEditingController(
      text: widget.existing?['vendorName'] as String? ?? '',
    );
    _memo = TextEditingController(
      text: widget.existing?['memo'] as String? ?? '',
    );
    _isSensitive =
        widget.existing?['isSensitive'] == true ||
        (widget.existing?['collaboration'] as JsonMap?)?['isSensitive'] == true;
  }

  @override
  // 비용 편집 컨트롤러를 정리합니다.
  // 금액과 메모 입력 필드는 화면이 닫히면 더 이상 필요하지 않습니다.
  void dispose() {
    _amount.dispose();
    _vendor.dispose();
    _memo.dispose();
    super.dispose();
  }

  // 비용 기록을 생성 또는 수정합니다.
  // 금액이 숫자로 파싱되지 않으면 저장하지 않고, 서버 계산에 잘못된 NaN 값이 들어가지 않게 합니다.
  Future<void> _save() async {
    final amount = num.tryParse(_amount.text.trim());
    if (amount == null) return;

    try {
      if (widget.existing == null) {
        // 새 지출은 오늘 날짜를 기본값으로 사용해 빠른 입력 흐름을 짧게 유지합니다.
        // 더 정확한 과거 날짜가 필요하면 이후 편집 흐름에서 기존 expenseDate를 보존해 수정합니다.
        await widget.onCreate(
          category: _category,
          amount: amount,
          expenseDate: DateFormat('yyyy-MM-dd').format(DateTime.now()),
          vendorName: _vendor.text.trim(),
          memo: _memo.text.trim(),
          isSensitive: _isSensitive,
        );
        if (!mounted) return;
        await _showRecordSavedDialog(context);
        if (!mounted) return;
        Navigator.of(context).pop();
        return;
      }

      final id = _asInt(widget.existing?['id']);
      if (id != null) {
        // 수정 시에는 원래 지출일을 유지해 비용 예측의 월별 집계가 의도치 않게 바뀌지 않도록 합니다.
        await widget.onUpdate(
          expenseId: id,
          category: _category,
          amount: amount,
          expenseDate:
              _dateInput(widget.existing?['expenseDate'] as String?) ??
              DateFormat('yyyy-MM-dd').format(DateTime.now()),
          vendorName: _vendor.text.trim(),
          memo: _memo.text.trim(),
          isSensitive: _isSensitive,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 비용 입력 화면을 구성합니다.
  // 카테고리와 금액은 예측 엔진의 주요 입력이므로 드롭다운과 숫자 입력으로 안정적으로 받습니다.
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: widget.existing == null ? '지출 기록 추가' : '지출 기록 수정',
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            key: const ValueKey('expense-editor-category'),
            initialValue: _expenseCategoryLabels.containsKey(_category)
                ? _category
                : 'other',
            decoration: const InputDecoration(labelText: '분류'),
            items: _expenseCategoryLabels.entries
                .map(
                  (entry) => DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
                )
                .toList(),
            onChanged: (value) {
              if (value == null) return;
              setState(() => _category = value);
            },
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('expense-editor-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '금액'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('expense-editor-vendor'),
            controller: _vendor,
            decoration: const InputDecoration(labelText: '사용처'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _memo,
            maxLines: 4,
            decoration: const InputDecoration(labelText: '메모'),
          ),
          const SizedBox(height: 14),
          _SensitiveSwitch(
            value: _isSensitive,
            onChanged: (value) => setState(() => _isSensitive = value),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('expense-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 병원 방문 기록 편집 화면입니다.
// 방문 사유, 처방, 비용, 첨부 자료를 관리하며 이후 방문 리포트 생성의 핵심 입력이 됩니다.
class _MedicalVisitEditorScreen extends StatefulWidget {
  // 병원 방문 기록 생성 또는 수정에 필요한 기존 값과 저장 콜백을 받습니다.
  // 새 기록에서는 진료비를 함께 받아 연결 지출 생성까지 한 흐름으로 처리할 수 있습니다.
  const _MedicalVisitEditorScreen({
    required this.existing,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final Future<void> Function({
    required String hospitalName,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required num? expenseAmount,
    bool isSensitive,
  })
  onCreate;
  final Future<void> Function({
    required int visitId,
    required String hospitalName,
    required String visitReason,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required String prescribedItems,
    required String followUpDate,
    required String notes,
    bool isSensitive,
  })
  onUpdate;

  @override
  // 병원 방문 편집 상태 객체를 생성합니다.
  // 여러 진료 필드와 민감 기록 설정을 한 화면에서 다루기 위해 별도 State로 분리합니다.
  State<_MedicalVisitEditorScreen> createState() =>
      _MedicalVisitEditorScreenState();
}

// 병원 방문 편집 화면의 병원명, 증상, 진단, 치료, 비용, 민감 여부를 관리합니다.
// 방문 기록은 리포트 입력 데이터로 쓰이므로 필드별 컨트롤러를 명확히 나눠 저장합니다.
class _MedicalVisitEditorScreenState extends State<_MedicalVisitEditorScreen> {
  late final TextEditingController _hospital;
  late final TextEditingController _symptoms;
  late final TextEditingController _diagnosis;
  late final TextEditingController _treatment;
  late final TextEditingController _expense;
  bool _isSensitive = false;

  @override
  // 기존 병원 방문 기록을 폼 상태로 복원합니다.
  // 방문 기록도 민감 정보가 될 수 있으므로 collaboration 메타데이터의 민감 여부까지 함께 봅니다.
  void initState() {
    super.initState();
    _hospital = TextEditingController(
      text: widget.existing?['hospitalName'] as String? ?? '',
    );
    _symptoms = TextEditingController(
      text: widget.existing?['symptoms'] as String? ?? '',
    );
    _diagnosis = TextEditingController(
      text: widget.existing?['diagnosis'] as String? ?? '',
    );
    _treatment = TextEditingController(
      text: widget.existing?['treatment'] as String? ?? '',
    );
    _expense = TextEditingController(
      text: _asNum(widget.existing?['expenseAmount'])?.round().toString() ?? '',
    );
    _isSensitive =
        widget.existing?['isSensitive'] == true ||
        (widget.existing?['collaboration'] as JsonMap?)?['isSensitive'] == true;
  }

  @override
  // 병원 방문 편집에 사용한 모든 입력 컨트롤러를 해제합니다.
  // 진료 기록 화면은 입력 필드가 많아 누락 없이 dispose하는 것이 중요합니다.
  void dispose() {
    _hospital.dispose();
    _symptoms.dispose();
    _diagnosis.dispose();
    _treatment.dispose();
    _expense.dispose();
    super.dispose();
  }

  // 병원 방문 기록을 생성 또는 수정합니다.
  // 새 기록에서는 선택 비용을 함께 만들 수 있고, 수정에서는 기존 방문의 세부 필드만 갱신합니다.
  Future<void> _save() async {
    try {
      if (widget.existing == null) {
        // 새 방문은 오늘 방문으로 기록하고, 선택 비용은 서버가 연결 지출로 함께 생성하게 전달합니다.
        await widget.onCreate(
          hospitalName: _hospital.text.trim(),
          symptoms: _symptoms.text.trim(),
          diagnosis: _diagnosis.text.trim(),
          treatment: _treatment.text.trim(),
          expenseAmount: num.tryParse(_expense.text.trim()),
          isSensitive: _isSensitive,
        );
        if (!mounted) return;
        await _showRecordSavedDialog(context);
        if (!mounted) return;
        Navigator.of(context).pop();
        return;
      }

      final id = _asInt(widget.existing?['id']);
      if (id != null) {
        // 수정 모드에서 현재 간단 편집 화면에 없는 처방/추적일/메모는 기존 값을 유지합니다.
        // 간단 저장 때문에 병원 기록의 세부 메모가 사라지지 않게 하기 위한 보호 장치입니다.
        await widget.onUpdate(
          visitId: id,
          hospitalName: _hospital.text.trim(),
          visitReason:
              widget.existing?['visitReason'] as String? ??
              _symptoms.text.trim(),
          symptoms: _symptoms.text.trim(),
          diagnosis: _diagnosis.text.trim(),
          treatment: _treatment.text.trim(),
          prescribedItems: widget.existing?['prescribedItems'] as String? ?? '',
          followUpDate:
              _dateInput(widget.existing?['followUpDate'] as String?) ?? '',
          notes: widget.existing?['notes'] as String? ?? '',
          isSensitive: _isSensitive,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 병원 방문 입력 화면을 렌더링합니다.
  // 증상, 진단, 치료, 관련 비용을 한 화면에 둬 이후 리포트 생성에 필요한 맥락을 빠뜨리지 않게 합니다.
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: widget.existing == null ? '병원 기록 추가' : '병원 기록 수정',
      child: Column(
        children: [
          TextField(
            key: const ValueKey('medical-visit-editor-hospital'),
            controller: _hospital,
            decoration: const InputDecoration(labelText: '병원명'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('medical-visit-editor-symptoms'),
            controller: _symptoms,
            decoration: const InputDecoration(labelText: '증상'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('medical-visit-editor-diagnosis'),
            controller: _diagnosis,
            decoration: const InputDecoration(labelText: '진단'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('medical-visit-editor-treatment'),
            controller: _treatment,
            decoration: const InputDecoration(labelText: '치료'),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('medical-visit-editor-expense'),
            controller: _expense,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '관련 비용'),
          ),
          const SizedBox(height: 14),
          _SensitiveSwitch(
            value: _isSensitive,
            onChanged: (value) => setState(() => _isSensitive = value),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('medical-visit-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 질환 편집 시트입니다.
// 장기 관리가 필요한 상태를 별도 목록으로 유지해 일정과 리포트가 건강 위험을 반영할 수 있게 합니다.
class _ConditionEditorSheet extends StatefulWidget {
  // 질환 생성 또는 수정용 바텀시트가 필요로 하는 기존 값과 저장 콜백을 받습니다.
  // 루트 화면은 이 콜백에서 API 호출과 건강 탭 새로고침을 담당합니다.
  const _ConditionEditorSheet({
    required this.existing,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final Future<void> Function({
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  })
  onCreate;
  final Future<void> Function({
    required int conditionId,
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  })
  onUpdate;

  @override
  // 질환 바텀시트 입력 상태를 관리할 State를 생성합니다.
  // 유형, 심각도, 상태 선택값은 이 State 안에서 서버 코드 형태로 유지됩니다.
  State<_ConditionEditorSheet> createState() => _ConditionEditorSheetState();
}

// 질환 바텀시트의 이름, 메모, 유형, 심각도, 상태 입력값을 관리합니다.
// 선택형 값은 서버가 이해하는 영문 코드로 유지하고 화면에서는 라벨만 변환해 보여줍니다.
class _ConditionEditorSheetState extends State<_ConditionEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _notes;
  String _type = 'chronic';
  String _severity = 'medium';
  String _status = 'active';

  @override
  // 기존 질환 값이 있으면 바텀시트 입력 상태에 반영합니다.
  // 새 질환은 만성 질환, 중간 심각도, active 상태를 기본값으로 시작합니다.
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.existing?['conditionName'] as String? ?? '',
    );
    _notes = TextEditingController(
      text: widget.existing?['notes'] as String? ?? '',
    );
    _type = widget.existing?['conditionType'] as String? ?? 'chronic';
    _severity = widget.existing?['severity'] as String? ?? 'medium';
    _status = widget.existing?['status'] as String? ?? 'active';
  }

  @override
  // 질환 입력 컨트롤러를 해제합니다.
  // 바텀시트가 닫힌 뒤에도 컨트롤러가 남지 않도록 수명주기를 맞춥니다.
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  // 질환 정보를 생성 또는 수정합니다.
  // 기존 진단일이 없으면 오늘 날짜를 기본값으로 보내 서버의 날짜 검증을 통과하게 합니다.
  Future<void> _save() async {
    final diagnosedOn =
        _dateInput(widget.existing?['diagnosedOn'] as String?) ??
        DateFormat('yyyy-MM-dd').format(DateTime.now());
    try {
      if (widget.existing == null) {
        // 새 질환은 선택한 유형/중증도/상태 코드를 그대로 서버에 전달합니다.
        // 화면 라벨은 별도 헬퍼에서만 바꾸고, 저장 payload는 API가 기대하는 영문 코드로 유지합니다.
        await widget.onCreate(
          conditionType: _type,
          conditionName: _name.text.trim(),
          severity: _severity,
          diagnosedOn: diagnosedOn,
          status: _status,
          notes: _notes.text.trim(),
        );
      } else {
        final id = _asInt(widget.existing?['id']);
        if (id != null) {
          // 수정 모드에서도 진단일이 비어 있으면 오늘 날짜를 채워 서버의 필수 날짜 검증을 통과시킵니다.
          await widget.onUpdate(
            conditionId: id,
            conditionType: _type,
            conditionName: _name.text.trim(),
            severity: _severity,
            diagnosedOn: diagnosedOn,
            status: _status,
            notes: _notes.text.trim(),
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 질환 입력 바텀시트를 구성합니다.
  // 유형, 심각도, 상태를 드롭다운으로 제한해 비용 예측 조건이 예측 가능한 값만 받게 합니다.
  Widget build(BuildContext context) {
    return _EditorSheet(
      title: widget.existing == null ? '질환 추가' : '질환 수정',
      child: Column(
        children: [
          TextField(
            key: const ValueKey('condition-editor-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: '질환명'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: '분류'),
            items: const [
              DropdownMenuItem(value: 'allergy', child: Text('알레르기')),
              DropdownMenuItem(value: 'chronic', child: Text('만성 질환')),
              DropdownMenuItem(value: 'injury', child: Text('부상')),
            ],
            onChanged: (value) => setState(() => _type = value ?? _type),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _severity,
            decoration: const InputDecoration(labelText: '심각도'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('주의')),
              DropdownMenuItem(value: 'medium', child: Text('관리')),
              DropdownMenuItem(value: 'high', child: Text('심각')),
            ],
            onChanged: (value) =>
                setState(() => _severity = value ?? _severity),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: '상태'),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('활성')),
              DropdownMenuItem(value: 'monitoring', child: Text('관찰')),
              DropdownMenuItem(value: 'resolved', child: Text('완료')),
            ],
            onChanged: (value) => setState(() => _status = value ?? _status),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('condition-editor-notes'),
            controller: _notes,
            maxLines: 3,
            decoration: const InputDecoration(labelText: '메모'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('condition-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 복약 편집 시트입니다.
// 약 이름, 용량, 시작일과 종료일을 정리해 돌봄 일정과 건강 요약에 연결합니다.
class _MedicationEditorSheet extends StatefulWidget {
  // 복약 생성 또는 수정용 바텀시트가 필요로 하는 기존 값과 저장 콜백을 받습니다.
  // 복약 정보는 일정과 병원 리포트에서 함께 쓰이므로 입력 구조를 별도로 분리했습니다.
  const _MedicationEditorSheet({
    required this.existing,
    required this.onCreate,
    required this.onUpdate,
  });

  final JsonMap? existing;
  final Future<void> Function({
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
  })
  onCreate;
  final Future<void> Function({
    required int medicationId,
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
  })
  onUpdate;

  @override
  // 복약 바텀시트 입력 상태를 관리할 State를 생성합니다.
  // 활성 여부와 복용 정보 컨트롤러는 _MedicationEditorSheetState가 보관합니다.
  State<_MedicationEditorSheet> createState() => _MedicationEditorSheetState();
}

// 복약 바텀시트의 약 이름, 용량, 빈도, 처방자, 활성 상태를 관리합니다.
// 저장할 때 시작일과 종료일을 정규화해 서버 복약 이력과 화면 상태가 어긋나지 않게 합니다.
class _MedicationEditorSheetState extends State<_MedicationEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _dosage;
  late final TextEditingController _frequency;
  late final TextEditingController _prescribedBy;
  bool _active = true;

  @override
  // 기존 복약 정보를 입력 상태로 복원합니다.
  // 새 복약은 활성 상태로 시작해 건강 탭과 리포트에 바로 반영되도록 합니다.
  void initState() {
    super.initState();
    _name = TextEditingController(
      text: widget.existing?['medicationName'] as String? ?? '',
    );
    _dosage = TextEditingController(
      text: widget.existing?['dosage'] as String? ?? '',
    );
    _frequency = TextEditingController(
      text: widget.existing?['frequencyText'] as String? ?? '',
    );
    _prescribedBy = TextEditingController(
      text: widget.existing?['prescribedBy'] as String? ?? '',
    );
    _active = widget.existing?['isActive'] != false;
  }

  @override
  // 복약 입력 컨트롤러를 해제합니다.
  // 약 이름, 용량, 빈도, 처방자 입력 컨트롤러를 모두 정리합니다.
  void dispose() {
    _name.dispose();
    _dosage.dispose();
    _frequency.dispose();
    _prescribedBy.dispose();
    super.dispose();
  }

  // 복약 정보를 생성 또는 수정합니다.
  // 시작일은 기존 값이 있으면 유지하고, 없으면 오늘 날짜를 기본값으로 사용합니다.
  Future<void> _save() async {
    final startedOn =
        _dateInput(widget.existing?['startedOn'] as String?) ??
        DateFormat('yyyy-MM-dd').format(DateTime.now());
    try {
      if (widget.existing == null) {
        // 새 복약은 종료일을 비워 현재 복용 중인 약으로 시작합니다.
        // 활성 스위치를 꺼서 저장할 수도 있으므로 isActive 값은 화면 상태를 그대로 보냅니다.
        await widget.onCreate(
          medicationName: _name.text.trim(),
          dosage: _dosage.text.trim(),
          frequencyText: _frequency.text.trim(),
          startedOn: startedOn,
          endedOn: '',
          prescribedBy: _prescribedBy.text.trim(),
          isActive: _active,
          notes: '',
        );
      } else {
        final id = _asInt(widget.existing?['id']);
        if (id != null) {
          // 수정 모드에서 화면에 없는 종료일과 메모는 기존 값을 보존해 복약 이력이 잘리지 않게 합니다.
          await widget.onUpdate(
            medicationId: id,
            medicationName: _name.text.trim(),
            dosage: _dosage.text.trim(),
            frequencyText: _frequency.text.trim(),
            startedOn: startedOn,
            endedOn: _dateInput(widget.existing?['endedOn'] as String?) ?? '',
            prescribedBy: _prescribedBy.text.trim(),
            isActive: _active,
            notes: widget.existing?['notes'] as String? ?? '',
          );
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  // 복약 입력 바텀시트를 구성합니다.
  // 활성 여부 스위치를 함께 두어 복용 종료 상태를 기록 삭제 없이 표현할 수 있게 합니다.
  Widget build(BuildContext context) {
    return _EditorSheet(
      title: widget.existing == null ? '복약 추가' : '복약 수정',
      child: Column(
        children: [
          TextField(
            key: const ValueKey('medication-editor-name'),
            controller: _name,
            decoration: const InputDecoration(labelText: '약 이름'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('medication-editor-dosage'),
            controller: _dosage,
            decoration: const InputDecoration(labelText: '복용량'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('medication-editor-frequency'),
            controller: _frequency,
            decoration: const InputDecoration(labelText: '복용 주기'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('medication-editor-prescribed-by'),
            controller: _prescribedBy,
            decoration: const InputDecoration(labelText: '처방 병원'),
          ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            value: _active,
            onChanged: (value) => setState(() => _active = value),
            contentPadding: EdgeInsets.zero,
            title: const Text('복용 중'),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('medication-editor-save'),
              onPressed: _save,
              style: _primaryButtonStyle(),
              child: const Text('저장'),
            ),
          ),
        ],
      ),
    );
  }
}

// 탭 내부 콘텐츠를 공통 여백과 스크롤 동작으로 감싸는 레이아웃 위젯입니다.
// 각 탭이 같은 화면 폭과 하단 여백을 사용하도록 해 하단 내비게이션과 겹치지 않게 합니다.
class _ScrollableTab extends StatelessWidget {
  // 새로고침 콜백과 sliver 목록을 받아 공통 스크롤 탭을 만듭니다.
  // 각 탭은 내부 카드만 넘기고 당겨서 새로고침 동작은 이 래퍼가 일관되게 처리합니다.
  const _ScrollableTab({required this.onRefresh, required this.slivers});

  final Future<void> Function() onRefresh;
  final List<Widget> slivers;

  @override
  // RefreshIndicator와 CustomScrollView를 조합해 탭 공통 스크롤 구조를 렌더링합니다.
  // AlwaysScrollableScrollPhysics로 내용이 적어도 새로고침 제스처가 동작하게 합니다.
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: slivers,
      ),
    );
  }
}

// 대시보드 상단의 반려견 요약 카드입니다.
// 선택된 반려견의 핵심 프로필과 빠른 편집 진입점을 한 번에 보여줍니다.
class _HeroCard extends StatelessWidget {
  // 선택된 반려견 요약과 프로필 편집 진입 콜백을 받습니다.
  // dog가 아직 없을 수 있으므로 렌더링 단계에서 기본 문구와 빈 값을 안전하게 처리합니다.
  const _HeroCard({required this.dog, required this.onOpenProfile});

  final JsonMap? dog;
  final Future<void> Function() onOpenProfile;

  @override
  // 반려견 이름, 견종, 체중, 프로필 버튼을 히어로 카드로 그립니다.
  // 대시보드 첫 화면에서 현재 선택 대상을 즉시 알 수 있게 시각적 강조를 줍니다.
  Widget build(BuildContext context) {
    final breed = dog?['breed'] as String? ?? '';
    final weight = _asNum(dog?['currentWeightKg']);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE9DD), Color(0xFFFFF3EB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: const BoxDecoration(
                  color: _surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.pets_rounded,
                  color: _primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dog?['name'] as String? ?? '반려견',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (breed.isNotEmpty) breed,
                        if (weight != null) '${weight.toStringAsFixed(1)}kg',
                      ].join(' · '),
                      style: const TextStyle(color: _textMuted),
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                key: const ValueKey('dog-profile-edit-open'),
                onPressed: onOpenProfile,
                child: const Text('프로필'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            '오늘 필요한 기록과 할 일을 빠르게 정리해두었어요.',
            style: TextStyle(height: 1.5, color: _textMuted),
          ),
        ],
      ),
    );
  }
}

// 가족 협업 패널은 보호자 목록, 역할, 최근 활동을 보여줍니다.
// 민감 기록과 담당자 기능을 사용자가 현재 가족 구조 안에서 이해할 수 있게 만드는 보조 화면입니다.
class _FamilyCollaborationPanel extends StatelessWidget {
  // 협업 권한, 가족 멤버, 일정, 활동, 숨겨진 민감 기록 수를 받습니다.
  // 서버가 계산한 접근 메타데이터를 그대로 사용해 클라이언트 권한 판단을 단순하게 유지합니다.
  const _FamilyCollaborationPanel({
    required this.access,
    required this.members,
    required this.schedules,
    required this.activity,
    required this.hiddenSensitiveCounts,
  });

  final JsonMap access;
  final List<JsonMap> members;
  final List<JsonMap> schedules;
  final List<JsonMap> activity;
  final JsonMap? hiddenSensitiveCounts;

  @override
  // 가족 협업 요약과 최근 활동을 카드 형태로 렌더링합니다.
  // 담당 일정과 숨겨진 민감 기록 수를 함께 보여주어 현재 계정의 역할을 빠르게 파악하게 합니다.
  Widget build(BuildContext context) {
    final role = access['role'] as String? ?? 'viewer';
    final userId = _asInt(access['userId']);
    final assignedToMe = userId == null
        ? 0
        : schedules.where((item) {
            final carePlan = item['carePlan'] as JsonMap?;
            return _asInt(carePlan?['responsibleUserId']) == userId;
          }).length;
    final hiddenCount = _asInt(hiddenSensitiveCounts?['total']) ?? 0;

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '가족 협업',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _StatChip(label: '내 권한', value: _roleLabel(role)),
              _StatChip(label: '보호자', value: '${members.length}명'),
              _StatChip(label: '내 담당', value: '$assignedToMe개'),
              _StatChip(label: '숨김 기록', value: '$hiddenCount개'),
            ],
          ),
          if (activity.isNotEmpty) ...[
            const SizedBox(height: 14),
            ...activity
                .take(3)
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${item['actorLabel'] ?? '가족'} · ${_activityActionLabel(item['action'] as String?)} · ${item['summary'] ?? ''}',
                      style: const TextStyle(color: _textMuted, height: 1.4),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

// 돌봄 일정 한 건을 카드 형태로 보여주는 위젯입니다.
// 일정 상태, 우선순위, 담당자, 민감 표시를 함께 표현해 다음 행동을 빠르게 판단하게 합니다.
class _ScheduleCard extends StatelessWidget {
  // 일정 JSON과 편집, 건너뛰기, 완료 콜백을 받아 한 장의 일정 카드를 만듭니다.
  // canEdit 값으로 버튼 노출을 제어해 viewer 권한 사용자가 수정 동작을 보지 않게 합니다.
  const _ScheduleCard({
    required this.item,
    required this.canEdit,
    required this.onEdit,
    required this.onSkip,
    required this.onComplete,
  });

  final JsonMap item;
  final bool canEdit;
  final Future<void> Function() onEdit;
  final Future<void> Function() onSkip;
  final Future<void> Function() onComplete;

  @override
  // 일정 제목, 날짜, 담당자, 지연 상태, 작업 버튼을 렌더링합니다.
  // carePlan 메타가 있으면 서버 계산 라벨을 우선 사용하고 없으면 로컬 라벨로 보완합니다.
  Widget build(BuildContext context) {
    final id = _asInt(item['id']);
    final carePlan = item['carePlan'] as JsonMap?;
    final failureStatus = carePlan?['failureStatus'] as String?;
    final typeLabel =
        carePlan?['typeLabel'] as String? ??
        _scheduleTypeLabels[item['scheduleType']] ??
        '돌봄';
    final responsibleLabel =
        carePlan?['responsibleLabel'] as String? ?? '담당자 미지정';
    final failureLabel = _careFailureLabel(failureStatus);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item['title'] as String? ?? '일정',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            [
              typeLabel,
              _formatDate(item['dueDate'] as String?),
              responsibleLabel,
              item['description'] as String? ?? '',
            ].where((value) => value.isNotEmpty).join(' · '),
            style: const TextStyle(color: _textMuted, height: 1.5),
          ),
          if (failureLabel != null) ...[
            const SizedBox(height: 8),
            _InlineStatusBadge(
              label: failureLabel,
              color: _careFailureColor(failureStatus),
            ),
          ],
          const SizedBox(height: 12),
          if (canEdit)
            Row(
              children: [
                OutlinedButton(
                  key: ValueKey('schedule-edit-$id'),
                  onPressed: onEdit,
                  child: const Text('수정'),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: ValueKey('schedule-skip-$id'),
                  onPressed: onSkip,
                  child: const Text('건너뛰기'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('schedule-complete-$id'),
                    onPressed: onComplete,
                    style: FilledButton.styleFrom(backgroundColor: _secondary),
                    child: const Text('완료'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

// 백엔드가 계산한 돌봄 계획 메타데이터를 요약해 보여주는 위젯입니다.
// 사용자가 왜 특정 일정이 중요한지 이해할 수 있도록 상태 배지와 설명을 함께 배치합니다.
class _CarePlanOverview extends StatelessWidget {
  // 오늘 화면에서 보여줄 일정 목록을 받아 케어 플랜 집계를 만듭니다.
  // 일정 카드보다 앞에 배치되어 사용자가 문제 상태를 먼저 확인할 수 있게 합니다.
  const _CarePlanOverview({required this.schedules});

  final List<JsonMap> schedules;

  @override
  // 일정 목록에서 지연, 중요 알림, 담당 미정 개수를 계산해 칩으로 표시합니다.
  // 계산 기준은 서버 carePlan 메타데이터를 사용해 백엔드 판단과 화면 표시를 맞춥니다.
  Widget build(BuildContext context) {
    final overdueCount = schedules.where((item) {
      final carePlan = item['carePlan'] as JsonMap?;
      final status = carePlan?['failureStatus'] as String?;
      return status == 'overdue' || status == 'missed_repeated';
    }).length;
    final pushCandidateCount = schedules
        .where(
          (item) =>
              (item['carePlan'] as JsonMap?)?['delivery'] == 'push_candidate',
        )
        .length;
    final missingAssigneeCount = schedules.where((item) {
      final carePlan = item['carePlan'] as JsonMap?;
      return carePlan?['responsibilitySource'] == 'none';
    }).length;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _StatChip(label: '대기 일정', value: '${schedules.length}개'),
        _StatChip(label: '지연', value: '$overdueCount개'),
        _StatChip(label: '중요 알림', value: '$pushCandidateCount개'),
        _StatChip(label: '담당 미정', value: '$missingAssigneeCount개'),
      ],
    );
  }
}

// 기록 카드 안에서 상태, 작성자, 공개 범위 같은 짧은 정보를 보여주는 공통 배지입니다.
// 색과 아이콘 의미를 통일해 여러 기록 목록에서 같은 정보를 같은 방식으로 읽게 합니다.
class _InlineStatusBadge extends StatelessWidget {
  // 짧은 상태 라벨과 강조 색상을 받아 작은 배지를 만듭니다.
  // 카드 내부에서 작성자, 민감 기록, 지연 같은 보조 상태를 반복적으로 표시합니다.
  const _InlineStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  // 라벨 색상에 맞춘 연한 배경과 굵은 텍스트로 상태 배지를 렌더링합니다.
  // Align을 사용해 줄 전체를 차지하지 않고 내용 길이만큼만 보이게 합니다.
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

// 민감 기록 여부를 켜고 끄는 공통 스위치입니다.
// viewer 권한 사용자에게 숨겨질 수 있는 정보임을 입력 순간부터 명확하게 보여줍니다.
class _SensitiveSwitch extends StatelessWidget {
  // 민감 기록 여부와 변경 콜백을 받아 공통 스위치 UI를 구성합니다.
  // 건강 로그, 지출, 병원 방문에서 같은 설명과 접근성 구조를 재사용합니다.
  const _SensitiveSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  // 민감 기록 스위치를 플랫폼 스타일에 맞게 렌더링합니다.
  // subtitle로 viewer에게 숨겨진다는 정책을 입력 순간에 설명합니다.
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      key: const ValueKey('record-sensitive-switch'),
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: const Text('민감 기록'),
      subtitle: const Text('viewer 권한 가족에게는 숨깁니다.'),
    );
  }
}

// 기록 목록 섹션의 공통 껍데기입니다.
// 건강 로그, 비용, 병원 방문 등 서로 다른 데이터도 같은 제목/비어 있음/목록 패턴으로 보여줍니다.
class _RecordsSection extends StatelessWidget {
  // 섹션 제목과 하위 기록 카드 목록을 받아 공통 목록 섹션을 만듭니다.
  // 빈 상태도 children으로 넘겨 같은 카드 틀 안에서 표시할 수 있습니다.
  const _RecordsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  // 제목과 기록 카드 목록을 SectionCard 안에 세로로 배치합니다.
  // 탭별 기록 종류가 달라도 동일한 여백과 제목 스타일을 유지합니다.
  Widget build(BuildContext context) {
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

// 기록 한 건을 메뉴처럼 눌러 수정할 수 있게 보여주는 카드입니다.
// 메타 배지와 설명 줄을 받아 기록 종류별 UI 차이는 줄이고 데이터 의미만 바꿉니다.
class _MenuRecordCard extends StatelessWidget {
  // 기록 한 건의 표시 정보와 메뉴 동작을 받아 편집 가능한 카드로 만듭니다.
  // 협업 메타데이터가 있으면 작성자, 수정 이력, 민감 상태 배지를 추가로 표시합니다.
  const _MenuRecordCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.canEdit,
    required this.menuKey,
    required this.onEdit,
    required this.onDelete,
    this.collaboration,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool canEdit;
  final Key menuKey;
  final Future<void> Function() onEdit;
  final Future<void> Function() onDelete;
  final JsonMap? collaboration;

  @override
  // 기록 제목, 보조 설명, 협업 배지, 더보기 메뉴를 렌더링합니다.
  // 편집 권한이 없는 경우 PopupMenuButton을 숨겨 읽기 전용 카드로 동작합니다.
  Widget build(BuildContext context) {
    final isSensitive = collaboration?['isSensitive'] == true;
    final authorLabel = collaboration?['authorLabel'] as String?;
    final historyLabel = collaboration?['historyLabel'] as String?;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: _textMuted, height: 1.4),
                  ),
                ],
                if (collaboration != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (authorLabel != null)
                        _InlineStatusBadge(
                          label: authorLabel,
                          color: _secondary,
                        ),
                      if (historyLabel != null)
                        _InlineStatusBadge(
                          label: historyLabel,
                          color: _textMuted,
                        ),
                      if (isSensitive)
                        const _InlineStatusBadge(label: '민감', color: _danger),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (canEdit)
            PopupMenuButton<String>(
              key: menuKey,
              onSelected: (value) async {
                if (value == 'edit') {
                  await onEdit();
                  return;
                }
                await onDelete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('수정')),
                PopupMenuItem(value: 'delete', child: Text('삭제')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.more_vert_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

// 화면 곳곳에서 반복되는 흰색 섹션 카드입니다.
// 제목, 보조 문구, 본문을 같은 여백 규칙으로 묶어 긴 대시보드에서도 시각적 리듬을 유지합니다.
class _SectionCard extends StatelessWidget {
  // 공통 카드 안에 넣을 child를 받아 섹션 외곽 스타일을 적용합니다.
  // 화면 곳곳의 패널이 같은 배경, 테두리, 내부 여백을 공유하도록 하는 작은 래퍼입니다.
  const _SectionCard({required this.child});

  final Widget child;

  @override
  // 흰 배경, 얇은 테두리, 둥근 모서리를 가진 섹션 박스를 렌더링합니다.
  // width를 double.infinity로 두어 부모 폭 안에서 안정적으로 늘어나게 합니다.
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _surfaceBorder),
      ),
      child: child,
    );
  }
}

// 주요 행동 버튼을 둥근 알약 형태로 보여주는 공통 컴포넌트입니다.
// 작은 화면에서도 탭 가능한 크기와 아이콘/문구 배치를 일관되게 유지합니다.
class _ActionPill extends StatelessWidget {
  // 라벨, 아이콘, 색상, 탭 콜백을 받아 빠른 작업 버튼을 만듭니다.
  // 카드 안의 주요 행동을 작고 반복 가능한 형태로 보여주기 위한 컴포넌트입니다.
  const _ActionPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Future<void> Function() onTap;

  @override
  // 알약 형태 배경과 아이콘/텍스트를 가진 탭 가능한 버튼을 렌더링합니다.
  // InkWell을 사용해 Material 터치 피드백을 유지합니다.
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

// 짧은 통계 값을 강조하는 칩입니다.
// 비용 예측, 기록 요약, 건강 상태처럼 숫자와 라벨을 빠르게 비교해야 하는 곳에서 사용합니다.
class _StatChip extends StatelessWidget {
  // 짧은 라벨과 값을 받아 대시보드 통계 칩을 만듭니다.
  // 숫자와 상태 문자열을 한눈에 비교할 수 있도록 세로 배치를 사용합니다.
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  // 통계 라벨과 값을 작은 박스로 렌더링합니다.
  // 여러 칩을 Wrap 안에 넣어 화면 폭에 따라 자연스럽게 줄바꿈되게 합니다.
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: _textMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

// 비용 예측 그래프 대신 목록으로 보여줄 때 사용하는 내부 데이터 구조입니다.
// 계산 결과를 화면용 라벨, 금액, 색상으로 바꿔 렌더링을 단순하게 만듭니다.
class _ForecastBreakdownEntry {
  // 예측 분해 항목의 라벨과 표시 값을 보관합니다.
  // 단순 표시 전용 구조라 별도 JSON 파싱 없이 화면에서 바로 만들어 사용합니다.
  const _ForecastBreakdownEntry({required this.label, required this.value});

  final String label;
  final String value;
}

// 비용 예측의 항목별 비중을 목록으로 보여주는 위젯입니다.
// 사용자가 어느 비용 축이 전체 예측을 끌어올리는지 바로 볼 수 있게 합니다.
class _ForecastBreakdownList extends StatelessWidget {
  // 예측 분해 항목 목록을 받아 고정비, 예방관리비, 위험조정비 같은 행을 만듭니다.
  // entries를 순서대로 렌더링해 서버 계산 결과의 우선순위를 유지합니다.
  const _ForecastBreakdownList({required this.entries});

  final List<_ForecastBreakdownEntry> entries;

  @override
  // 예측 분해 항목을 행 단위로 렌더링합니다.
  // 마지막 항목을 제외하고 간격을 넣어 작은 카드 안에서도 구분이 또렷하게 보이게 합니다.
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          for (var index = 0; index < entries.length; index++) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    entries[index].label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  entries[index].value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (index != entries.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

// 비용 예측 인사이트 목록입니다.
// 단순 금액뿐 아니라 주의할 점, 행동 제안, 신뢰도 설명을 함께 보여줍니다.
class _ForecastInsightList extends StatelessWidget {
  // 서버가 내려준 예측 인사이트 목록을 받습니다.
  // 각 인사이트는 별도 타일로 나누어 경고, 추천, 비용 영향이 섞여도 읽기 쉽게 구성합니다.
  const _ForecastInsightList({required this.insights});

  final List<JsonMap> insights;

  @override
  // 인사이트 목록을 세로 타일 묶음으로 렌더링합니다.
  // 항목 사이에 일정한 간격을 둬 여러 경고가 이어져도 카드 경계가 명확합니다.
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < insights.length; index++) ...[
          _ForecastInsightTile(insight: insights[index]),
          if (index != insights.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

// 인사이트 한 건을 아이콘과 함께 보여주는 타일입니다.
// kind 값에 따라 색과 의미를 나눠 경고와 추천을 구분합니다.
class _ForecastInsightTile extends StatelessWidget {
  // 예측 인사이트 한 건의 JSON을 받아 타일을 만듭니다.
  // kind 값에 따라 색상과 아이콘을 바꾸어 위험, 절감, 안내 성격을 구분합니다.
  const _ForecastInsightTile({required this.insight});

  final JsonMap insight;

  @override
  // 인사이트 제목, 설명, 월간 영향 금액을 강조 타일로 렌더링합니다.
  // monthlyImpact가 양수일 때만 금액을 보여주어 불필요한 빈 표시를 줄입니다.
  Widget build(BuildContext context) {
    final kind = insight['kind'] as String?;
    final color = _forecastInsightColor(kind);
    final monthlyImpact = _asNum(insight['monthlyImpact']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(_forecastInsightIcon(kind), color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        insight['title'] as String? ?? '예측 인사이트',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (monthlyImpact != null && monthlyImpact > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        _won(monthlyImpact),
                        style: TextStyle(
                          color: color,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  insight['body'] as String? ?? '',
                  style: const TextStyle(
                    color: _textMuted,
                    height: 1.45,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 병원 방문 리포트 요약 카드입니다.
// 최근 변화, 질문거리, 부족한 기록을 한 화면에서 정리해 다음 진료 준비를 돕습니다.
class _VisitReportSummaryCard extends StatelessWidget {
  // 최신 방문 리포트 원본, 구조화 요약, 공유 상태를 받아 요약 카드를 만듭니다.
  // summary가 없으면 서버가 렌더링한 텍스트를 그대로 보여주는 후퇴 경로를 제공합니다.
  const _VisitReportSummaryCard({
    required this.report,
    required this.summary,
    required this.share,
  });

  final JsonMap report;
  final JsonMap? summary;
  final JsonMap? share;

  @override
  // 방문 리포트의 구조화 요약을 여러 작은 섹션으로 렌더링합니다.
  // 최근 변화, 질문 목록, 누락 기록을 분리해 다음 병원 방문 준비에 바로 쓰기 좋게 구성합니다.
  Widget build(BuildContext context) {
    final summary = this.summary;
    if (summary == null) {
      return Text(
        report['renderedText'] as String? ?? '',
        style: const TextStyle(height: 1.6),
      );
    }

    final recent30 = summary['recent30Days'] as JsonMap?;
    final weightTrend = recent30?['weightTrend'] as JsonMap?;
    final changes = _jsonMapList(recent30?['changes']);
    final questions = _jsonMapList(summary['questionList']);
    final missingRecords = _jsonMapList(summary['missingRecords']);
    final medications = _jsonMapList(summary['activeMedications']);
    final conditions = _jsonMapList(summary['conditions']);
    final visits = _jsonMapList(summary['recentVisits']);
    final share = this.share ?? (summary['share'] as JsonMap?);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _StatChip(
              label: '30일 증상',
              value: '${_asInt(recent30?['symptomCount']) ?? 0}건',
            ),
            _StatChip(
              label: '30일 방문',
              value: '${_asInt(recent30?['visitCount']) ?? 0}회',
            ),
            _StatChip(label: '체중 변화', value: _weightTrendLabel(weightTrend)),
            _StatChip(
              label: '공유 준비',
              value: share?['pdfStatus'] == 'ready' ? 'PDF 가능' : '텍스트',
            ),
          ],
        ),
        const SizedBox(height: 18),
        _ReportListSection(
          title: '최근 30일 변화',
          items: changes,
          titleKey: 'title',
          bodyKey: 'detail',
          emptyText: '최근 30일 변화 기록이 없습니다.',
        ),
        const SizedBox(height: 16),
        _ReportListSection(
          title: '수의사에게 물어볼 질문',
          items: questions,
          titleKey: 'question',
          bodyKey: 'reason',
          trailingKey: 'priority',
          emptyText: '제안 질문이 없습니다.',
        ),
        const SizedBox(height: 16),
        _ReportListSection(
          title: '주의해야 할 누락 기록',
          items: missingRecords,
          titleKey: 'title',
          bodyKey: 'reason',
          trailingKey: 'severity',
          emptyText: '큰 누락 기록이 없습니다.',
        ),
        if (medications.isNotEmpty || conditions.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReportCompactSection(
            title: '복약·질환',
            lines: [
              ...medications
                  .take(4)
                  .map((item) => item['label'] as String? ?? '복약 기록'),
              ...conditions
                  .take(4)
                  .map((item) => item['name'] as String? ?? '질환 기록'),
            ],
          ),
        ],
        if (visits.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReportCompactSection(
            title: '최근 방문',
            lines: visits
                .take(4)
                .map((item) => item['label'] as String? ?? '방문 기록')
                .toList(),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          report['notice'] as String? ??
              summary['notice'] as String? ??
              '진료 판단은 수의사와 상담해 주세요.',
          style: const TextStyle(color: _textMuted, height: 1.45, fontSize: 12),
        ),
      ],
    );
  }
}

// 리포트 목록 섹션입니다.
// 여러 방문 리포트나 예측 결과를 같은 목록 문법으로 표시하기 위해 분리했습니다.
class _ReportListSection extends StatelessWidget {
  // 리포트의 구조화 항목 목록을 제목/본문/보조값 키로 받아 공통 섹션을 만듭니다.
  // 서버가 내려주는 서로 다른 항목 구조를 같은 UI로 표시하기 위해 키 이름을 인자로 받습니다.
  const _ReportListSection({
    required this.title,
    required this.items,
    required this.titleKey,
    required this.bodyKey,
    required this.emptyText,
    this.trailingKey,
  });

  final String title;
  final List<JsonMap> items;
  final String titleKey;
  final String bodyKey;
  final String emptyText;
  final String? trailingKey;

  @override
  // 리포트 항목이 있으면 타일 목록으로, 없으면 빈 상태 문구로 렌더링합니다.
  // trailingKey가 있는 항목은 우선순위나 심각도 같은 보조 라벨도 함께 표시합니다.
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Text(emptyText, style: const TextStyle(color: _textMuted))
        else
          for (var index = 0; index < items.length; index++) ...[
            _ReportListTile(
              title: items[index][titleKey] as String? ?? title,
              body: items[index][bodyKey] as String? ?? '',
              trailing: trailingKey == null
                  ? null
                  : items[index][trailingKey] as String?,
            ),
            if (index != items.length - 1) const SizedBox(height: 8),
          ],
      ],
    );
  }
}

// 리포트 목록의 한 행입니다.
// 생성일, 제목, 핵심 요약을 압축해서 사용자가 과거 리포트를 빠르게 찾을 수 있게 합니다.
class _ReportListTile extends StatelessWidget {
  // 리포트 목록 안의 항목 한 건을 표시할 제목, 본문, 보조 라벨을 받습니다.
  // trailing 값은 색상과 라벨 변환에 사용되어 중요한 항목을 더 눈에 띄게 합니다.
  const _ReportListTile({
    required this.title,
    required this.body,
    this.trailing,
  });

  final String title;
  final String body;
  final String? trailing;

  @override
  // 리포트 항목을 아이콘, 제목, 본문, 심각도 라벨로 렌더링합니다.
  // body가 비어 있으면 본문 줄을 숨겨 카드 높이가 불필요하게 늘어나지 않게 합니다.
  Widget build(BuildContext context) {
    final color = _reportSeverityColor(trailing);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        _reportSeverityLabel(trailing),
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: const TextStyle(
                      color: _textMuted,
                      height: 1.4,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 리포트 안의 짧은 하위 섹션입니다.
// 긴 설명을 작은 묶음으로 쪼개 모바일 화면에서 읽기 쉽게 만듭니다.
class _ReportCompactSection extends StatelessWidget {
  // 짧은 문자열 목록을 받아 리포트 안의 보조 섹션을 만듭니다.
  // 복약, 질환, 최근 방문처럼 상세 카드보다 간단한 요약이 필요한 곳에 사용합니다.
  const _ReportCompactSection({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  // 제목 아래에 짧은 bullet 스타일 줄들을 배치합니다.
  // 긴 설명 없이 핵심 목록만 보여주기 위해 간단한 텍스트 구조를 유지합니다.
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        ...lines.map(
          (line) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• $line', style: const TextStyle(height: 1.45)),
          ),
        ),
      ],
    );
  }
}

// 비용 예측의 계산 근거와 신뢰도를 설명하는 카드입니다.
// 숫자만 보여주지 않고 어떤 데이터가 예측에 반영됐는지 사용자에게 드러냅니다.
class _ForecastExplanationCard extends StatelessWidget {
  // 예측 설명 JSON을 받아 계산 근거, 품종 프로필, 비용 요인을 보여주는 카드를 만듭니다.
  // 서버 설명 구조가 일부 비어 있어도 null 안전 변환 함수로 화면이 유지되게 합니다.
  const _ForecastExplanationCard({
    required this.explanation,
    required this.forecast,
  });

  final JsonMap explanation;
  final JsonMap? forecast;

  @override
  // 비용 예측의 근거를 사용자가 이해하기 쉬운 말로 렌더링합니다.
  // 서버의 상세 assumptions는 유지하되 앱 화면에는 핵심 이유만 노출합니다.
  Widget build(BuildContext context) {
    final breedProfile = _jsonMapOrNull(explanation['breedProfile']);
    final drivers = _jsonMapList(explanation['drivers']);
    final plainSummary = _plainForecastSummary(
      forecast: forecast,
      breedProfile: breedProfile,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '왜 이렇게 계산됐나요',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          '입력한 프로필과 기록을 기준으로 매달 준비하면 좋을 비용을 나눠 계산했어요.',
          style: TextStyle(fontSize: 15, color: _textMuted, height: 1.5),
        ),
        if (breedProfile != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _InfoPill(
                label:
                    '${breedProfile['displayName'] as String? ?? '견종'} · ${breedProfile['sizeLabel'] as String? ?? ''}',
              ),
              _InfoPill(
                label: _forecastMatchTypeLabel(
                  breedProfile['matchType'] as String?,
                ),
              ),
            ],
          ),
        ],
        if (plainSummary.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            '추정 근거',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          ...plainSummary.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '• $item',
                style: const TextStyle(height: 1.55, color: _textMuted),
              ),
            ),
          ),
        ],
        if (drivers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            '비용을 키운 항목',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          ...drivers
              .take(5)
              .map((driver) => _ForecastDriverTile(driver: driver)),
        ],
      ],
    );
  }
}

// 비용 예측을 움직인 개별 요인을 보여주는 타일입니다.
// 고정비, 계획된 돌봄, 위험 대비금 같은 섹션별 근거를 분리해서 설명합니다.
class _ForecastDriverTile extends StatelessWidget {
  // 비용 드라이버 한 건의 JSON을 받아 영향 금액과 이유를 표시합니다.
  // 예측 설명 카드 안에서 반복되는 항목이라 별도 컴포넌트로 분리했습니다.
  const _ForecastDriverTile({required this.driver});

  final JsonMap driver;

  @override
  // 비용 드라이버의 이름, 월 영향 금액, 설명을 작은 카드로 렌더링합니다.
  // 금액과 이유를 한 번에 보여주어 사용자가 어떤 요인이 예측을 끌어올리는지 이해하게 합니다.
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _plainForecastDriverLabel(
                    driver['label'] as String? ?? '비용 요인',
                  ),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                _won(driver['monthlyImpact']),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _plainForecastDriverReason(driver),
            style: const TextStyle(color: _textMuted, height: 1.45),
          ),
        ],
      ),
    );
  }
}

// 짧은 정보성 라벨을 보여주는 공통 알약 위젯입니다.
// 화면 밀도를 높이면서도 상태값을 텍스트 본문과 구분해 읽게 합니다.
class _InfoPill extends StatelessWidget {
  // 짧은 정보 라벨을 받아 둥근 칩 형태로 표시합니다.
  // 품종, 수명, 출처처럼 설명 카드 안에서 여러 개 나열되는 메타 정보를 담습니다.
  const _InfoPill({required this.label});

  final String label;

  @override
  // 정보 라벨을 배경색이 있는 작은 칩으로 렌더링합니다.
  // Wrap 안에서 자연스럽게 줄바꿈되도록 고정 폭을 두지 않습니다.
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}

// 목록이 비어 있을 때 보여주는 간단한 안내 줄입니다.
// 각 섹션에서 별도 빈 상태 UI를 만들지 않아도 최소 안내를 제공할 수 있습니다.
class _EmptyLine extends StatelessWidget {
  // 빈 목록에서 보여줄 안내 문구를 받습니다.
  // 섹션별로 다른 빈 상태 문장을 재사용 가능한 작은 위젯으로 표시합니다.
  const _EmptyLine(this.text);

  final String text;

  @override
  // 빈 상태 안내 문구를 보조 색상으로 렌더링합니다.
  // 아래쪽 여백을 포함해 목록 카드 안에서 다음 요소와 붙지 않게 합니다.
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(color: _textMuted)),
    );
  }
}

// 날짜와 보조 정보를 한 줄 카드로 보여주는 공통 위젯입니다.
// 일정, 방문, 기록처럼 날짜가 기준이 되는 데이터의 표시 방식을 통일합니다.
class _DateTile extends StatelessWidget {
  // 날짜 입력 라벨, 현재 값, 선택 콜백을 받아 탭 가능한 날짜 필드를 만듭니다.
  // TextField가 아닌 InputDecorator를 사용해 직접 입력보다 선택기를 통한 포맷 일관성을 우선합니다.
  const _DateTile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  // 날짜 값과 달력 아이콘을 입력 필드처럼 보이게 렌더링합니다.
  // 값이 없으면 선택 안내 문구를 표시해 사용자가 다음 행동을 알 수 있게 합니다.
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Row(
          children: [
            Expanded(child: Text(value.isEmpty ? '날짜 선택' : value)),
            const Icon(Icons.calendar_month_outlined, color: _textMuted),
          ],
        ),
      ),
    );
  }
}

// 전체 화면 편집 플로우의 공통 스캐폴드입니다.
// 저장 버튼, 취소 동작, 오류 표시를 같은 패턴으로 묶어 편집 화면 간 차이를 줄입니다.
class _EditorScaffold extends StatelessWidget {
  // 전체 화면 편집 페이지의 제목과 본문을 받습니다.
  // 프로필, 일정, 건강 로그처럼 깊은 편집 흐름에서 동일한 AppBar와 카드 레이아웃을 씁니다.
  const _EditorScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  // 전체 화면 편집 UI를 Scaffold와 ScrollView로 렌더링합니다.
  // 키보드와 긴 입력 폼을 고려해 본문을 스크롤 가능한 카드 안에 배치합니다.
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: _bg,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              sliver: SliverToBoxAdapter(child: _SectionCard(child: child)),
            ),
          ],
        ),
      ),
    );
  }
}

// 바텀시트 형태 편집 UI의 공통 레이아웃입니다.
// 질환과 복약처럼 현재 화면 맥락을 유지한 채 빠르게 수정하는 흐름에 사용합니다.
class _EditorSheet extends StatelessWidget {
  // 바텀시트 편집 UI의 제목과 본문을 받습니다.
  // 질환과 복약처럼 짧은 보조 데이터를 현재 화면 위에서 빠르게 수정할 때 사용합니다.
  const _EditorSheet({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  // 둥근 상단 모서리와 키보드 여백을 가진 바텀시트 편집 화면을 렌더링합니다.
  // viewInsets.bottom을 더해 키보드가 올라와도 저장 버튼이 가려지지 않게 합니다.
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

// 기록 저장 후 사용자에게 결과를 알려주는 공통 확인 다이얼로그입니다.
// 저장 성공 피드백을 일정하게 유지해 사용자가 방금 한 행동을 확신할 수 있게 합니다.
// 새 기록 저장 후 사용자에게 후속 행동을 고르게 하는 공통 확인 다이얼로그입니다.
// 빠른 입력을 계속할지 대시보드로 돌아갈지 같은 흐름을 각 편집 화면에서 반복 구현하지 않게 합니다.
Future<void> _showRecordSavedDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('기록이 저장되었어요'),
        content: const Text('대시보드로 돌아가서 새 기록을 확인할까요?'),
        actions: [
          TextButton(
            key: const ValueKey('record-success-primary'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('계속 입력'),
          ),
          FilledButton(
            key: const ValueKey('record-success-secondary'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('대시보드로'),
          ),
        ],
      );
    },
  );
}

// 주요 저장/제출 버튼의 공통 스타일을 반환합니다.
// 높이, 둥근 모서리, 색상, 글자 굵기를 통일해 화면별 버튼 크기 차이를 줄입니다.
ButtonStyle _primaryButtonStyle() {
  return FilledButton.styleFrom(
    backgroundColor: _primary,
    foregroundColor: Colors.white,
    minimumSize: const Size.fromHeight(54),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
  );
}

// 하단 탭 enum을 화면 제목으로 변환합니다.
// 탭 이름을 한곳에서 관리하면 AppBar와 테스트 기대 문구가 엇갈릴 가능성이 줄어듭니다.
String _tabTitle(_DashboardTab tab) {
  return switch (tab) {
    _DashboardTab.today => '오늘 해야 할 일',
    _DashboardTab.records => '기록 아카이브',
    _DashboardTab.health => '건강 관리',
    _DashboardTab.reports => '리포트와 예측',
  };
}

// 질환 타입 코드를 건강 탭에서 읽을 수 있는 라벨로 바꿉니다.
// 서버 코드값이 늘어나도 기본값은 만성 질환으로 표시해 화면이 빈 문자열을 보여주지 않게 합니다.
String _conditionTypeLabel(String? value) {
  return switch (value) {
    'allergy' => '알레르기',
    'injury' => '부상',
    _ => '만성 질환',
  };
}

// 가족 멤버 역할 코드를 짧은 라벨로 변환합니다.
// 현재는 제품 내 권한 이름을 그대로 보여주지만, 한국어 권한명으로 바꾸려면 여기만 수정하면 됩니다.
String _roleLabel(String? value) {
  return switch (value) {
    'owner' => 'Owner',
    'editor' => 'Editor',
    'viewer' => 'Viewer',
    _ => '-',
  };
}

// 활동 피드 action 코드를 사용자에게 보일 동사로 바꿉니다.
// 알 수 없는 action은 서버 원문을 그대로 보여줘 디버깅 단서를 잃지 않게 합니다.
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

// 가족 멤버 드롭다운에서 쓸 표시 이름을 만듭니다.
// 이름이 있으면 이름을 우선하고, 없으면 이메일과 역할을 조합해 선택지를 구분합니다.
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

// ISO 날짜 문자열을 화면 표시용 yyyy.MM.dd로 바꿉니다.
// 파싱할 수 없는 값은 빈 문자열로 돌려 잘못된 날짜가 그대로 노출되지 않게 합니다.
String _formatDate(String? value) {
  final date = value == null ? null : DateTime.tryParse(value);
  if (date == null) return '';
  return DateFormat('yyyy.MM.dd').format(date);
}

// API 날짜 문자열을 입력 폼용 yyyy-MM-dd로 정규화합니다.
// 서버로 다시 보낼 때 같은 형식을 유지하기 위한 헬퍼입니다.
String? _dateInput(String? value) {
  final date = value == null ? null : DateTime.tryParse(value);
  if (date == null) return null;
  return DateFormat('yyyy-MM-dd').format(date);
}

// 숫자 금액을 원화 표시 문자열로 바꿉니다.
// null이나 파싱 실패는 0원으로 처리해 요약 카드가 예외 없이 렌더링되게 합니다.
String _won(Object? value) {
  final amount = _asNum(value) ?? 0;
  return '${NumberFormat.decimalPattern('ko_KR').format(amount.round())}원';
}

// 체중 추세 JSON을 짧은 한국어 라벨로 바꿉니다.
// 리포트 카드에서 숫자 변화 방향을 빠르게 보여주기 위한 표시 전용 함수입니다.
String _weightTrendLabel(JsonMap? trend) {
  if (trend == null) return '기록 부족';
  final deltaKg = _asNum(trend['deltaKg']) ?? 0;
  if (deltaKg == 0) return '변화 없음';
  final direction = deltaKg > 0 ? '증가' : '감소';
  return '$direction ${deltaKg.abs().toStringAsFixed(1)}kg';
}

// 리포트 심각도에 맞는 강조 색을 고릅니다.
// 질문, 부족한 기록, 인사이트가 같은 색 규칙으로 표시되도록 공통화했습니다.
Color _reportSeverityColor(String? value) {
  return switch (value) {
    'high' => _danger,
    'medium' => _expense,
    'low' => _health,
    _ => _primary,
  };
}

// 리포트 심각도 코드를 짧은 라벨로 바꿉니다.
// 알 수 없는 값은 원문을 유지해 서버 변경을 화면에서 발견하기 쉽게 합니다.
String _reportSeverityLabel(String? value) {
  return switch (value) {
    'high' => '중요',
    'medium' => '확인',
    'low' => '참고',
    _ => value ?? '',
  };
}

// 돌봄 일정 실패 상태를 화면 배지 문구로 바꿉니다.
// 정상 상태는 null을 반환해 불필요한 배지가 표시되지 않게 합니다.
String? _careFailureLabel(String? value) {
  return switch (value) {
    'missed_repeated' => '반복 지연: 담당자 확인 필요',
    'overdue' => '예정일 지남',
    'due_today' => '오늘까지',
    'due_soon' => '이번 주 예정',
    _ => null,
  };
}

// 돌봄 일정 실패 상태에 맞는 색을 고릅니다.
// 지연, 오늘 예정, 반복 누락을 한눈에 구분할 수 있게 합니다.
Color _careFailureColor(String? value) {
  return switch (value) {
    'missed_repeated' => _danger,
    'overdue' => _expense,
    'due_today' => _primary,
    _ => _health,
  };
}

// 일정 목록을 예정일 오름차순으로 정렬합니다.
// 날짜가 비어 있는 항목은 뒤로 보내 오늘 해야 할 일정이 먼저 보이게 합니다.
int _compareScheduleDate(JsonMap a, JsonMap b) {
  final left = DateTime.tryParse(a['dueDate'] as String? ?? '');
  final right = DateTime.tryParse(b['dueDate'] as String? ?? '');
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return left.compareTo(right);
}

// 기록 목록을 가장 관련 있는 이벤트 날짜 기준으로 최신순 정렬합니다.
// 건강 로그, 비용, 방문 기록이 서로 다른 날짜 필드명을 쓰기 때문에 _bestDate로 통합합니다.
int _compareByEventDateDesc(JsonMap a, JsonMap b) {
  final left = _bestDate(a);
  final right = _bestDate(b);
  if (left == null && right == null) return 0;
  if (left == null) return 1;
  if (right == null) return -1;
  return right.compareTo(left);
}

// 업데이트 시각 또는 생성 시각 기준 최신순 정렬입니다.
// 질환, 복약, 리포트처럼 명확한 이벤트 날짜보다 변경 시각이 중요한 목록에서 사용합니다.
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

// 서로 다른 기록 JSON에서 정렬에 사용할 가장 적절한 날짜를 찾습니다.
// 건강 로그, 지출, 병원 방문이 각기 다른 날짜 필드명을 쓰므로 후보 키를 순서대로 검사합니다.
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

// API 응답의 id처럼 여러 숫자 표현을 int로 변환합니다.
// JSON 직렬화 과정에서 int, num, String이 섞일 수 있어 모든 화면 진입점에서 같은 변환을 씁니다.
int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

// 동적 JSON 값이 Map이면 JsonMap으로 안전하게 변환합니다.
// key가 문자열이 아닌 Map도 화면 코드가 다룰 수 있도록 문자열 key로 바꿉니다.
JsonMap? _jsonMapOrNull(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, dynamic item) => MapEntry(key.toString(), item));
  }
  return null;
}

// API 응답에서 동적 JSON 배열을 안전하게 Map 목록으로 변환합니다.
// 백엔드가 null이나 예상 밖 값을 내려도 화면 코드가 바로 예외를 던지지 않게 방어합니다.
List<JsonMap> _jsonMapList(Object? value) {
  if (value is! List) return const [];
  return value.map(_jsonMapOrNull).whereType<JsonMap>().toList(growable: false);
}

// API 응답이나 입력 문자열을 숫자로 변환합니다.
// 비용, 체중, 예측값처럼 num으로 다루는 값을 한 곳에서 파싱합니다.
num? _asNum(Object? value) {
  if (value is num) return value;
  if (value is String) return num.tryParse(value);
  return null;
}

// 비용 예측에서 품종 매칭이 어떻게 되었는지 설명하는 라벨입니다.
// exact, mixed, 체중 대체 매칭을 구분해 사용자가 예측 신뢰도를 이해하게 합니다.
String _forecastMatchTypeLabel(String? value) {
  return switch (value) {
    'exact' => '견종 직접 매칭',
    'mixed' => '믹스/혼합견 규칙',
    'size_fallback' => '체중 기반 대체',
    _ => '기본 프로필',
  };
}

// 서버가 내려주는 상세 계산 로그를 보호자용 짧은 문장으로 바꿉니다.
// 앱 화면에서는 계산식보다 어떤 기록이 영향을 줬는지가 먼저 보여야 합니다.
List<String> _plainForecastSummary({
  required JsonMap? forecast,
  required JsonMap? breedProfile,
}) {
  final assumptions = forecast?['assumptions'] as JsonMap?;
  final breakdown = forecast?['breakdown'] as JsonMap?;
  final historyModel = assumptions?['historyModel'] as JsonMap?;
  final clinicFeeModel = assumptions?['clinicFeeModel'] as JsonMap?;
  final confidenceLevel = forecast?['confidenceLevel'] as String?;
  final breedName = breedProfile?['displayName'] as String? ?? '입력한 견종/체중';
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
    lines.add('아직 지출 기록이 적어서 견종, 체중, 평균적인 병원비 기준을 더 많이 사용했어요.');
  }

  if (clinicFeeModel?['available'] == true) {
    final weightBracket = clinicFeeModel?['weightBracketKg'];
    final weightText = weightBracket == null ? '' : ' 체중 $weightBracket kg에 맞춰';
    lines.add('병원비가 너무 낮게 잡히지 않도록$weightText 기본 진료비를 보정했어요.');
  }

  lines.add(_plainConfidenceLine(confidenceLevel));
  return lines;
}

String _plainAgeStageLine(String value) {
  return switch (value) {
    '성장기' => '성장기라 예방접종과 초기 검진 비용을 조금 더 잡았어요.',
    '시니어' => '나이가 많아 정기 검진과 병원비 여유분을 더 잡았어요.',
    '노령기' => '나이가 많아 정기 검진과 병원비 여유분을 더 잡았어요.',
    _ => '현재 나이에 맞춰 검진과 병원비 여유분을 조정했어요.',
  };
}

String _plainConfidenceLine(String? value) {
  return switch (value) {
    'high' => '기록이 충분해서 이번 예측은 비교적 안정적인 편이에요.',
    'medium' => '기록이 어느 정도 있어 예측 정확도가 중간 정도예요.',
    _ => '기록이 더 쌓이면 이 금액은 더 개인화될 수 있어요.',
  };
}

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

String _plainForecastDriverReason(JsonMap driver) {
  final label = driver['label'] as String? ?? '';
  if (label.contains('기본 식비')) {
    return '체중에 맞춰 매달 필요한 사료비를 잡았어요.';
  }
  if (label.contains('미용') || label.contains('코트')) {
    return '견종 특성상 필요한 미용과 털 관리 비용이에요.';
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

// 비용 예측 인사이트 종류에 맞는 색을 반환합니다.
// 주의, 행동 제안, 신뢰도 설명을 카드 색으로 빠르게 구분합니다.
Color _forecastInsightColor(String? value) {
  return switch (value) {
    'attention' => _primary,
    'confidence' => _secondary,
    'action' => _hospital,
    _ => _textMuted,
  };
}

// 비용 예측 인사이트 종류에 맞는 아이콘을 반환합니다.
// 텍스트를 읽기 전에도 인사이트 성격을 파악할 수 있게 합니다.
IconData _forecastInsightIcon(String? value) {
  return switch (value) {
    'attention' => Icons.priority_high_rounded,
    'confidence' => Icons.insights_rounded,
    'action' => Icons.task_alt_rounded,
    _ => Icons.info_outline_rounded,
  };
}

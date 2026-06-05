import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'api/api_client.dart';
import 'services/local_notification_service.dart';
import 'services/session_store.dart';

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

const _scheduleTypeLabels = {
  'medication': '복약',
  'heartworm': '심장사상충',
  'deworming': '구충',
  'vaccine': '예방접종',
  'checkup': '건강검진',
  'grooming': '미용·위생',
  'custom': '기타',
};

const _bowelTypeLabels = {
  'normal': '정상',
  'soft': '무름',
  'hard': '딱딱',
  'blood': '혈변',
  'unknown': '미확인',
};

/// 배변 상태 코드에 맞춰 건강 탭 배지와 차트에서 사용할 색상을 선택합니다.
Color _bowelTypeColor(String? type) {
  return switch (type) {
    'blood' => _danger,
    'soft' => _expense,
    'hard' => _textMuted,
    'normal' => _secondary,
    _ => _textMuted,
  };
}

/// 앱 루트가 부팅, 인증, 온보딩, 실제 셸 중 어떤 화면을 보여줄지 나타냅니다.
enum _RootPhase { booting, auth, onboarding, shell }

/// 하단 내비게이션에서 선택 가능한 주요 대시보드 탭을 정의합니다.
enum _DashboardTab { today, records, health, reports }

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

/// 전역 테마와 루트 의존성을 구성하는 최상위 MaterialApp 위젯입니다.
class PawPlanApp extends StatelessWidget {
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

  /// Paw Plan App 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 세션 복원, 반려동물 선택, 탭 전환 등 앱의 최상위 상태를 소유합니다.
class _PawPlanRoot extends StatefulWidget {
  const _PawPlanRoot({
    required this.apiClient,
    required this.notifications,
    required this.sessionStore,
  });

  final ApiClient apiClient;
  final LocalNotificationService notifications;
  final SessionStore sessionStore;

  @override
  State<_PawPlanRoot> createState() => _PawPlanRootState();
}

/// 반려견과 고양이 데이터를 모두 관리하며 화면 콜백을 API 호출로 연결합니다.
class _PawPlanRootState extends State<_PawPlanRoot> {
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

  JsonMap? get _selectedDog {
    for (final dog in _dogs) {
      if (_asInt(dog['id']) == _selectedDogId) {
        return dog;
      }
    }
    return _dogs.isEmpty ? null : _dogs.first;
  }

  // ── Cat state ────────────────────────────────────────────────────────────
  String _activePetType = 'dog'; // 'dog' | 'cat'

  final List<JsonMap> _cats = [];
  int? _selectedCatId;

  JsonMap? _catDashboard;
  JsonMap? _catForecast;
  JsonMap? _catLatestReport;
  final List<JsonMap> _catSchedules = [];
  final List<JsonMap> _catHealthLogs = [];
  final List<JsonMap> _catExpenses = [];
  final List<JsonMap> _catMedicalVisits = [];
  final List<JsonMap> _catConditions = [];
  final List<JsonMap> _catMedications = [];
  final List<JsonMap> _catVisitReports = [];
  final List<JsonMap> _catMembers = [];
  final List<JsonMap> _catActivity = [];

  JsonMap? _expenseStats;
  JsonMap? _catExpenseStats;

  JsonMap? get _selectedCat {
    for (final cat in _cats) {
      if (_asInt(cat['id']) == _selectedCatId) return cat;
    }
    return _cats.isEmpty ? null : _cats.first;
  }
  // ─────────────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  /// 저장된 세션 토큰을 복원하고 사용자 상태에 따라 첫 화면 단계를 결정합니다.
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
      await _loadAllPets(refreshDashboard: true);
    } catch (_) {
      widget.apiClient.clearSession();
      await widget.sessionStore.clear();
      if (!mounted) return;
      setState(() => _phase = _RootPhase.auth);
    }
  }

  /// Function 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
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

  /// Function 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<T?> _safeLoad<T>(Future<T> Function() load) async {
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  /// 반려견 목록을 가져오고 선택값이 없으면 첫 반려견을 기본 선택합니다.
  Future<void> _loadDogs({bool refreshDashboard = false}) async {
    final dogs = await widget.apiClient.dogs();
    final prevId = _selectedDogId;
    final nextId = dogs.any((d) => _asInt(d['id']) == prevId)
        ? prevId
        : (dogs.isEmpty ? null : _asInt(dogs.first['id']));
    if (!mounted) return;
    setState(() {
      _dogs
        ..clear()
        ..addAll(dogs);
      _selectedDogId = nextId;
    });
    if (refreshDashboard && nextId != null) await _loadDashboard();
  }

  /// 반려견과 고양이 목록을 함께 불러와 활성 반려동물 선택 상태를 정리합니다.
  Future<void> _loadAllPets({bool refreshDashboard = false}) async {
    final results = await Future.wait<List<JsonMap>>([
      widget.apiClient.dogs(),
      widget.apiClient.cats(),
    ]);
    final dogs = results[0];
    final cats = results[1];

    final prevDogId = _selectedDogId;
    final nextDogId = dogs.any((d) => _asInt(d['id']) == prevDogId)
        ? prevDogId
        : (dogs.isEmpty ? null : _asInt(dogs.first['id']));
    final prevCatId = _selectedCatId;
    final nextCatId = cats.any((c) => _asInt(c['id']) == prevCatId)
        ? prevCatId
        : (cats.isEmpty ? null : _asInt(cats.first['id']));

    if (!mounted) return;
    setState(() {
      _dogs
        ..clear()
        ..addAll(dogs);
      _selectedDogId = nextDogId;
      _cats
        ..clear()
        ..addAll(cats);
      _selectedCatId = nextCatId;
      if (dogs.isEmpty && cats.isNotEmpty) _activePetType = 'cat';
      if (cats.isEmpty && dogs.isNotEmpty) _activePetType = 'dog';
    });

    if (dogs.isEmpty && cats.isEmpty) {
      if (!mounted) return;
      setState(() {
        _phase = _RootPhase.onboarding;
        _clearDashboardData();
        _clearCatDashboardData();
      });
      return;
    }

    if (refreshDashboard) {
      if (_activePetType == 'cat' && nextCatId != null) {
        await _loadCatDashboard();
      } else if (nextDogId != null) {
        await _loadDashboard();
      }
    }

    if (!mounted) return;
    setState(() => _phase = _RootPhase.shell);
  }

  /// 고양이 선택이 사라졌을 때 고양이 대시보드 관련 캐시를 비웁니다.
  void _clearCatDashboardData() {
    _catDashboard = null;
    _catForecast = null;
    _catLatestReport = null;
    _catSchedules.clear();
    _catHealthLogs.clear();
    _catExpenses.clear();
    _catMedicalVisits.clear();
    _catConditions.clear();
    _catMedications.clear();
    _catVisitReports.clear();
    _catMembers.clear();
    _catActivity.clear();
    _catExpenseStats = null;
  }

  /// 반려견 선택이 사라졌을 때 반려견 대시보드 관련 캐시를 비웁니다.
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
    _expenseStats = null;
  }

  /// 선택된 반려견의 대시보드, 기록, 리포트 데이터를 한 번에 갱신합니다.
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
      _safeLoad(() => widget.apiClient.expenseStats(dogId)),
    ]);

    if (!mounted) return;
    setState(() {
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
      _expenseStats = results[10] as JsonMap?;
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

    await widget.notifications.syncCareReminders(_schedules);
  }

  /// 선택된 고양이의 대시보드, 기록, 리포트 데이터를 한 번에 갱신합니다.
  Future<void> _loadCatDashboard() async {
    final catId = _selectedCatId;
    if (catId == null) return;

    final results = await Future.wait<dynamic>([
      widget.apiClient.catDashboard(catId),
      widget.apiClient.catCareSchedules(catId),
      widget.apiClient.catHealthLogs(catId),
      widget.apiClient.catExpenses(catId),
      widget.apiClient.catMedicalVisits(catId),
      widget.apiClient.catConditions(catId),
      widget.apiClient.catMedications(catId),
      _safeLoad(() => widget.apiClient.latestCatForecast(catId)),
      _safeLoad(() => widget.apiClient.latestCatVisitReport(catId)),
      widget.apiClient.catVisitReports(catId),
      _safeLoad(() => widget.apiClient.catExpenseStats(catId)),
    ]);

    if (!mounted) return;
    setState(() {
      _catDashboard = results[0] as JsonMap;
      _catSchedules
        ..clear()
        ..addAll((results[1] as List<JsonMap>)..sort(_compareScheduleDate));
      _catHealthLogs
        ..clear()
        ..addAll((results[2] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _catExpenses
        ..clear()
        ..addAll((results[3] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _catMedicalVisits
        ..clear()
        ..addAll((results[4] as List<JsonMap>)..sort(_compareByEventDateDesc));
      _catConditions
        ..clear()
        ..addAll((results[5] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      _catMedications
        ..clear()
        ..addAll((results[6] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      _catForecast = results[7] as JsonMap?;
      _catLatestReport = results[8] as JsonMap?;
      _catVisitReports
        ..clear()
        ..addAll((results[9] as List<JsonMap>)..sort(_compareByUpdatedAtDesc));
      _catExpenseStats = results[10] as JsonMap?;
      final collaboration = _catDashboard?['collaboration'] as JsonMap?;
      _catMembers
        ..clear()
        ..addAll(
          ((collaboration?['members'] as List<dynamic>?) ?? const [])
              .cast<JsonMap>(),
        );
      _catActivity
        ..clear()
        ..addAll(
          ((collaboration?['recentActivity'] as List<dynamic>?) ?? const [])
              .cast<JsonMap>(),
        );
    });

    await widget.notifications.syncCareReminders(_catSchedules);
  }

  /// 현재 반려동물 유형에 맞춰 화면 전체 데이터를 다시 불러옵니다.
  Future<void> _refreshShell() async {
    if (_activePetType == 'cat') {
      await _runBusy(_loadCatDashboard);
    } else {
      await _runBusy(_loadDashboard);
    }
  }

  /// 세션 저장소와 API 토큰을 비운 뒤 인증 화면으로 되돌립니다.
  Future<void> _logout() async {
    widget.apiClient.clearSession();
    await widget.sessionStore.clear();
    if (!mounted) return;
    setState(() {
      _phase = _RootPhase.auth;
      _dogs.clear();
      _cats.clear();
      _selectedDogId = null;
      _selectedCatId = null;
      _activePetType = 'dog';
      _clearDashboardData();
      _clearCatDashboardData();
    });
  }

  /// 인증 요청 후 세션 토큰을 저장하고 반려동물 목록을 다시 불러옵니다.
  Future<void> _login(String email, String password) async {
    await _runBusy(() async {
      await widget.apiClient.login(email: email, password: password);
      final token = widget.apiClient.accessToken;
      if (token != null) {
        await widget.sessionStore.saveToken(token);
      }
      await _loadAllPets(refreshDashboard: true);
    });
  }

  /// 회원가입 후 받은 세션으로 앱을 시작할 수 있게 세션 저장소를 갱신합니다.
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
      await _loadAllPets(refreshDashboard: true);
    });
  }

  /// 온보딩 폼 값을 반려견 또는 고양이 등록 API로 보내고 셸 화면으로 진입합니다.
  Future<void> _submitOnboarding({
    required String petType,
    required JsonMap petData,
    required List<JsonMap> conditions,
  }) async {
    await _runBusy(() async {
      final baseDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
      if (petType == 'cat') {
        await widget.apiClient.onboardCat({
          'cat': petData,
          'conditions': conditions,
          'baseDate': baseDate,
        });
        setState(() => _activePetType = 'cat');
      } else {
        await widget.apiClient.onboardDog({
          'dog': petData,
          'conditions': conditions,
          'baseDate': baseDate,
        });
        setState(() => _activePetType = 'dog');
      }
      await _loadAllPets(refreshDashboard: true);
    });
  }

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateDog(JsonMap payload, {Uint8List? avatarBytes}) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.updateDog(dogId: dogId, payload: payload);
      await _loadDogs(refreshDashboard: true);
    });
  }

  /// 기존 계정에 새 강아지를 추가 등록하고 기본 일정과 비용 예측을 함께 생성합니다.
  Future<void> _createDog(JsonMap payload, {Uint8List? avatarBytes}) async {
    await _runBusy(() async {
      final baseDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final result = await widget.apiClient.onboardDog({
        'dog': payload,
        'conditions': const [],
        'baseDate': baseDate,
      });
      final createdDogId = _asInt(result['dogId']);
      if (mounted) {
        setState(() {
          _activePetType = 'dog';
          if (createdDogId != null) _selectedDogId = createdDogId;
        });
      }
      await _loadAllPets(refreshDashboard: true);
    });
  }

  /// 기존 계정에 새 고양이를 추가 등록하고 기본 일정과 비용 예측을 함께 생성합니다.
  Future<void> _createCat(JsonMap payload, {Uint8List? avatarBytes}) async {
    await _runBusy(() async {
      final baseDate = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final result = await widget.apiClient.onboardCat({
        'cat': payload,
        'conditions': const [],
        'baseDate': baseDate,
      });
      final createdCatId = _asInt(result['catId']);
      if (mounted) {
        setState(() {
          _activePetType = 'cat';
          if (createdCatId != null) _selectedCatId = createdCatId;
        });
      }
      await _loadAllPets(refreshDashboard: true);
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCat(JsonMap payload, {Uint8List? avatarBytes}) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.updateCat(catId: catId, payload: payload);
      final cats = await widget.apiClient.cats();
      final nextCatId = cats.any((c) => _asInt(c['id']) == catId)
          ? catId
          : null;
      if (!mounted) return;
      setState(() {
        _cats
          ..clear()
          ..addAll(cats);
        _selectedCatId = nextCatId;
      });
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 케어 일정을 삭제하고 대시보드와 알림 예약을 다시 맞춥니다.
  Future<void> _deleteSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCareSchedule(scheduleId);
      await _loadDashboard();
    });
  }

  /// skip Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _skipSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.skipSchedule(scheduleId);
      await _loadDashboard();
    });
  }

  /// complete Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _completeSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.completeSchedule(scheduleId);
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteHealthLog(int logId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteHealthLog(logId);
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createBowelLog(String bowelType) async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createHealthLog(
        dogId: dogId,
        logType: 'bowel',
        title: '배변 기록',
        memo: '',
        recordedAt: DateTime.now().toIso8601String(),
        metadata: {'bowelType': bowelType},
      );
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteExpense(int expenseId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteExpense(expenseId);
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteMedicalVisit(int visitId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteMedicalVisit(visitId);
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCondition(int conditionId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCondition(conditionId);
      await _loadDashboard();
    });
  }

  /// 현재 선택된 반려견의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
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

  /// 현재 선택된 반려견의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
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

  /// 현재 선택된 반려견의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteMedication(int medicationId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteMedication(medicationId);
      await _loadDashboard();
    });
  }

  /// 반려견 비용 예측을 재계산하고 리포트 탭에 최신 결과를 반영합니다.
  Future<void> _recalculateForecast() async {
    final dogId = _selectedDogId;
    if (dogId == null) return;
    await _runBusy(() async {
      await widget.apiClient.recalculateForecast(dogId);
      await _loadDashboard();
    });
  }

  /// 반려견 병원 방문 리포트를 생성한 뒤 최신 리포트와 이력을 갱신합니다.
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

  // ── Cat action methods ───────────────────────────────────────────────────

  Future<void> _createCatSchedule({
    required String scheduleType,
    required String title,
    required String dueDate,
    required String description,
    required String priority,
    int? repeatCycleDays,
    int? assignedToUserId,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatCareSchedule(
        catId: catId,
        scheduleType: scheduleType,
        title: title,
        dueDate: dueDate,
        description: description,
        priority: priority,
        repeatCycleDays: repeatCycleDays,
        assignedToUserId: assignedToUserId,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatSchedule({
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
      await widget.apiClient.updateCatCareSchedule(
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
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 케어 일정을 삭제하고 대시보드와 알림 예약을 다시 맞춥니다.
  Future<void> _deleteCatSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatCareSchedule(scheduleId);
      await _loadCatDashboard();
    });
  }

  /// skip Cat Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _skipCatSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.skipCatSchedule(scheduleId);
      await _loadCatDashboard();
    });
  }

  /// complete Cat Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _completeCatSchedule(int scheduleId) async {
    await _runBusy(() async {
      await widget.apiClient.completeCatSchedule(scheduleId);
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatHealthLog({
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive = false,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatHealthLog(
        catId: catId,
        logType: logType,
        title: title,
        memo: memo,
        recordedAt: DateTime.now().toIso8601String(),
        valueNumeric: valueNumeric,
        valueUnit: valueUnit,
        isSensitive: isSensitive,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatHealthLog({
    required int logId,
    required String logType,
    required String title,
    required String memo,
    num? valueNumeric,
    String? valueUnit,
    bool isSensitive = false,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateCatHealthLog(
        logId: logId,
        logType: logType,
        title: title,
        memo: memo,
        recordedAt: DateTime.now().toIso8601String(),
        valueNumeric: valueNumeric,
        valueUnit: valueUnit,
        isSensitive: isSensitive,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCatHealthLog(int logId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatHealthLog(logId);
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatBowelLog(String bowelType) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatHealthLog(
        catId: catId,
        logType: 'bowel',
        title: '배변 기록',
        memo: '',
        recordedAt: DateTime.now().toIso8601String(),
        metadata: {'bowelType': bowelType},
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatExpense({
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive = false,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatExpense(
        catId: catId,
        category: category,
        amount: amount,
        expenseDate: expenseDate,
        vendorName: vendorName,
        memo: memo,
        isSensitive: isSensitive,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatExpense({
    required int expenseId,
    required String category,
    required num amount,
    required String expenseDate,
    required String vendorName,
    required String memo,
    bool isSensitive = false,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateCatExpense(
        expenseId: expenseId,
        category: category,
        amount: amount,
        expenseDate: expenseDate,
        vendorName: vendorName,
        memo: memo,
        isSensitive: isSensitive,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCatExpense(int expenseId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatExpense(expenseId);
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatMedicalVisit({
    required String hospitalName,
    required String symptoms,
    required String diagnosis,
    required String treatment,
    required num? expenseAmount,
    bool isSensitive = false,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    await _runBusy(() async {
      await widget.apiClient.createCatMedicalVisit(
        catId: catId,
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
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatMedicalVisit({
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
      await widget.apiClient.updateCatMedicalVisit(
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
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCatMedicalVisit(int visitId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatMedicalVisit(visitId);
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatCondition({
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatCondition(
        catId: catId,
        conditionType: conditionType,
        conditionName: conditionName,
        severity: severity,
        diagnosedOn: diagnosedOn,
        status: status,
        notes: notes,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatCondition({
    required int conditionId,
    required String conditionType,
    required String conditionName,
    required String severity,
    required String diagnosedOn,
    required String status,
    required String notes,
  }) async {
    await _runBusy(() async {
      await widget.apiClient.updateCatCondition(
        conditionId: conditionId,
        conditionType: conditionType,
        conditionName: conditionName,
        severity: severity,
        diagnosedOn: diagnosedOn,
        status: status,
        notes: notes,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCatCondition(int conditionId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatCondition(conditionId);
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 새 기록을 서버에 저장하고 관련 대시보드 데이터를 갱신합니다.
  Future<void> _createCatMedication({
    required String medicationName,
    required String dosage,
    required String frequencyText,
    required String startedOn,
    required String endedOn,
    required String prescribedBy,
    required bool isActive,
    required String notes,
  }) async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.createCatMedication(
        catId: catId,
        medicationName: medicationName,
        dosage: dosage,
        frequencyText: frequencyText,
        startedOn: startedOn,
        endedOn: endedOn,
        prescribedBy: prescribedBy,
        isActive: isActive,
        notes: notes,
      );
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기존 기록을 수정한 뒤 화면 목록과 요약 값을 다시 불러옵니다.
  Future<void> _updateCatMedication({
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
      await widget.apiClient.updateCatMedication(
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
      await _loadCatDashboard();
    });
  }

  /// 현재 선택된 고양이의 기록을 삭제하고 화면 상태를 최신 서버 상태로 맞춥니다.
  Future<void> _deleteCatMedication(int medicationId) async {
    await _runBusy(() async {
      await widget.apiClient.deleteCatMedication(medicationId);
      await _loadCatDashboard();
    });
  }

  /// 고양이 비용 예측을 재계산하고 리포트 탭에 최신 결과를 반영합니다.
  Future<void> _recalculateCatForecast() async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.recalculateCatForecast(catId);
      await _loadCatDashboard();
    });
  }

  /// 고양이 병원 방문 리포트를 생성한 뒤 최신 리포트와 이력을 갱신합니다.
  Future<void> _generateCatReport() async {
    final catId = _selectedCatId;
    if (catId == null) return;
    await _runBusy(() async {
      await widget.apiClient.generateCatVisitReport(catId);
      await _loadCatDashboard();
      final catName = _selectedCat?['name'] as String? ?? '반려묘';
      await widget.notifications.showReportReady(catName);
    });
  }

  // ── Per-pet-type editor openers ──────────────────────────────────────────

  Future<void> _openAddDogEditor() async {
    final defaultBirthDate = DateFormat(
      'yyyy-MM-dd',
    ).format(DateTime.now().subtract(const Duration(days: 365 * 3)));
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DogEditorScreen(
          dog: {
            'name': '',
            'breed': '',
            'birthDate': defaultBirthDate,
            'sex': 'female',
            'neutered': true,
            'currentWeightKg': null,
            'targetWeightKg': null,
            'activityLevel': 'medium',
            'insuranceStatus': 'none',
            'notes': '',
          },
          title: '강아지 추가',
          submitLabel: '추가하기',
          onSave: _createDog,
        ),
      ),
    );
  }

  Future<void> _openAddCatEditor() async {
    final defaultBirthDate = DateFormat(
      'yyyy-MM-dd',
    ).format(DateTime.now().subtract(const Duration(days: 365 * 3)));
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DogEditorScreen(
          dog: {
            'name': '',
            'breed': '',
            'birthDate': defaultBirthDate,
            'sex': 'female',
            'neutered': true,
            'currentWeightKg': null,
            'targetWeightKg': null,
            'activityLevel': 'medium',
            'insuranceStatus': 'none',
            'notes': '',
          },
          title: '고양이 추가',
          submitLabel: '추가하기',
          breedLabel: '품종',
          onSave: _createCat,
        ),
      ),
    );
  }

  Future<void> _openCurrentPetEditor() async {
    if (_activePetType == 'cat') {
      final cat = _selectedCat;
      if (cat == null) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _DogEditorScreen(
            dog: cat,
            title: '프로필 수정',
            submitLabel: '저장',
            breedLabel: '품종',
            onSave: _updateCat,
          ),
        ),
      );
    } else {
      await _openDogEditor();
    }
  }

  /// 현재 반려동물 유형에 맞는 케어 일정 에디터를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetScheduleEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ScheduleEditorScreen(
          existing: existing,
          members: _activePetType == 'cat' ? _catMembers : _members,
          onCreate: _activePetType == 'cat'
              ? _createCatSchedule
              : _createSchedule,
          onUpdate: _activePetType == 'cat'
              ? _updateCatSchedule
              : _updateSchedule,
        ),
      ),
    );
  }

  /// 현재 반려동물 유형에 맞는 건강 로그 에디터를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetHealthLogEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _HealthLogEditorScreen(
          existing: existing,
          onCreate: _activePetType == 'cat'
              ? _createCatHealthLog
              : _createHealthLog,
          onUpdate: _activePetType == 'cat'
              ? _updateCatHealthLog
              : _updateHealthLog,
        ),
      ),
    );
  }

  /// 현재 반려동물 유형에 맞는 지출 에디터를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetExpenseEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _ExpenseEditorScreen(
          existing: existing,
          onCreate: _activePetType == 'cat'
              ? _createCatExpense
              : _createExpense,
          onUpdate: _activePetType == 'cat'
              ? _updateCatExpense
              : _updateExpense,
        ),
      ),
    );
  }

  /// 현재 반려동물 유형에 맞는 병원 방문 에디터를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetMedicalVisitEditor({JsonMap? existing}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _MedicalVisitEditorScreen(
          existing: existing,
          onCreate: _activePetType == 'cat'
              ? _createCatMedicalVisit
              : _createMedicalVisit,
          onUpdate: _activePetType == 'cat'
              ? _updateCatMedicalVisit
              : _updateMedicalVisit,
        ),
      ),
    );
  }

  /// 현재 반려동물 유형에 맞는 질환 에디터 시트를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetConditionEditor({JsonMap? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ConditionEditorSheet(
        existing: existing,
        onCreate: _activePetType == 'cat'
            ? _createCatCondition
            : _createCondition,
        onUpdate: _activePetType == 'cat'
            ? _updateCatCondition
            : _updateCondition,
      ),
    );
  }

  /// 현재 반려동물 유형에 맞는 복약 에디터 시트를 열고 저장 콜백을 연결합니다.
  Future<void> _openCurrentPetMedicationEditor({JsonMap? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MedicationEditorSheet(
        existing: existing,
        onCreate: _activePetType == 'cat'
            ? _createCatMedication
            : _createMedication,
        onUpdate: _activePetType == 'cat'
            ? _updateCatMedication
            : _updateMedication,
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────

  Future<void> _openDogEditor() async {
    final dog = _selectedDog;
    if (dog == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _DogEditorScreen(
          dog: dog,
          title: '프로필 수정',
          submitLabel: '저장',
          onSave: _updateDog,
        ),
      ),
    );
  }

  /// Paw Plan Root State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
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
        hasDogs: _dogs.isNotEmpty,
        hasCats: _cats.isNotEmpty,
      ),
      _RootPhase.shell => _buildShell(),
    };
  }

  /// build Shell 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Widget _buildShell() {
    final isCat = _activePetType == 'cat';
    final petProfile = isCat ? _selectedCat : _selectedDog;
    final currentDashboard = isCat ? _catDashboard : _dashboard;
    final currentSchedules = isCat ? _catSchedules : _schedules;
    final currentHealthLogs = isCat ? _catHealthLogs : _healthLogs;
    final currentExpenses = isCat ? _catExpenses : _expenses;
    final currentVisits = isCat ? _catMedicalVisits : _medicalVisits;
    final currentConditions = isCat ? _catConditions : _conditions;
    final currentMedications = isCat ? _catMedications : _medications;
    final currentReports = isCat ? _catVisitReports : _visitReports;
    final currentForecast = isCat ? _catForecast : _forecast;
    final currentLatestReport = isCat ? _catLatestReport : _latestReport;
    final currentMembers = isCat ? _catMembers : _members;
    final currentActivity = isCat ? _catActivity : _activity;
    final currentExpenseStats = isCat ? _catExpenseStats : _expenseStats;

    final access = (currentDashboard?['access'] as JsonMap?) ?? const {};
    final canEditRecords =
        access['canEditRecords'] == true ||
        access['role'] == 'owner' ||
        access['role'] == 'editor';

    final hasBothTypes = _dogs.isNotEmpty && _cats.isNotEmpty;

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
              petProfile?['name'] as String? ?? 'PawPlan',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(
              _tabTitle(_tab),
              style: const TextStyle(fontSize: 13, color: _textMuted),
            ),
          ],
        ),
        actions: [
          if (hasBothTypes)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'dog',
                    label: Text('🐕', style: TextStyle(fontSize: 16)),
                  ),
                  ButtonSegment(
                    value: 'cat',
                    label: Text('🐈', style: TextStyle(fontSize: 16)),
                  ),
                ],
                selected: {_activePetType},
                onSelectionChanged: (sel) => _runBusy(() async {
                  setState(() => _activePetType = sel.first);
                  if (sel.first == 'cat') {
                    await _loadCatDashboard();
                  } else {
                    await _loadDashboard();
                  }
                }),
                showSelectedIcon: false,
                style: ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('dashboard-refresh-button'),
            onPressed: _busy ? null : _refreshShell,
            icon: const Icon(Icons.refresh_rounded),
          ),
          if (!isCat && _dogs.length > 1)
            PopupMenuButton<int>(
              key: const ValueKey('page-header-dog-switcher'),
              onSelected: (dogId) => _runBusy(() async {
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
          if (isCat && _cats.length > 1)
            PopupMenuButton<int>(
              key: const ValueKey('page-header-cat-switcher'),
              onSelected: (catId) => _runBusy(() async {
                setState(() => _selectedCatId = catId);
                await _loadCatDashboard();
              }),
              itemBuilder: (context) => _cats
                  .map(
                    (item) => PopupMenuItem<int>(
                      value: _asInt(item['id']),
                      child: Text(item['name'] as String? ?? '반려묘'),
                    ),
                  )
                  .toList(),
              child: const Padding(
                padding: EdgeInsets.only(right: 16),
                child: Icon(Icons.expand_more_rounded),
              ),
            ),
          PopupMenuButton<String>(
            key: const ValueKey('app-settings-menu'),
            onSelected: (value) {
              if (value == 'add_dog') {
                _openAddDogEditor();
                return;
              }
              if (value == 'add_cat') {
                _openAddCatEditor();
                return;
              }
              if (value == 'logout') _logout();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'add_dog',
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, size: 20),
                    SizedBox(width: 12),
                    Text('강아지 추가'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'add_cat',
                child: Row(
                  children: [
                    Icon(Icons.add_circle_outline_rounded, size: 20),
                    SizedBox(width: 12),
                    Text('고양이 추가'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    Icon(Icons.logout_rounded, size: 20),
                    SizedBox(width: 12),
                    Text('로그아웃'),
                  ],
                ),
              ),
            ],
            icon: const Icon(Icons.more_vert_rounded),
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
              _DashboardTab.today => _TodayTab(
                dog: petProfile,
                dashboard: currentDashboard,
                access: access,
                members: currentMembers,
                activity: currentActivity,
                schedules: currentSchedules,
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onOpenProfile: _openCurrentPetEditor,
                onCreateSchedule: () => _openCurrentPetScheduleEditor(),
                onEditSchedule: (item) =>
                    _openCurrentPetScheduleEditor(existing: item),
                onDeleteSchedule: isCat ? _deleteCatSchedule : _deleteSchedule,
                onSkipSchedule: isCat ? _skipCatSchedule : _skipSchedule,
                onCompleteSchedule: isCat
                    ? _completeCatSchedule
                    : _completeSchedule,
                onCreateHealthLog: () => _openCurrentPetHealthLogEditor(),
                onCreateExpense: () => _openCurrentPetExpenseEditor(),
                onCreateMedicalVisit: () => _openCurrentPetMedicalVisitEditor(),
              ),
              _DashboardTab.records => _RecordsTab(
                healthLogs: currentHealthLogs,
                expenses: currentExpenses,
                visits: currentVisits,
                expenseStats: currentExpenseStats,
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onEditHealth: (item) =>
                    _openCurrentPetHealthLogEditor(existing: item),
                onDeleteHealth: isCat ? _deleteCatHealthLog : _deleteHealthLog,
                onEditExpense: (item) =>
                    _openCurrentPetExpenseEditor(existing: item),
                onDeleteExpense: isCat ? _deleteCatExpense : _deleteExpense,
                onEditVisit: (item) =>
                    _openCurrentPetMedicalVisitEditor(existing: item),
                onDeleteVisit: isCat
                    ? _deleteCatMedicalVisit
                    : _deleteMedicalVisit,
              ),
              _DashboardTab.health => _HealthTab(
                conditions: currentConditions,
                medications: currentMedications,
                healthLogs: currentHealthLogs,
                targetWeightKg: _asNum(petProfile?['targetWeightKg']),
                canEditRecords: canEditRecords,
                onRefresh: _refreshShell,
                onCreateCondition: () => _openCurrentPetConditionEditor(),
                onEditCondition: (item) =>
                    _openCurrentPetConditionEditor(existing: item),
                onDeleteCondition: isCat
                    ? _deleteCatCondition
                    : _deleteCondition,
                onCreateMedication: () => _openCurrentPetMedicationEditor(),
                onEditMedication: (item) =>
                    _openCurrentPetMedicationEditor(existing: item),
                onDeleteMedication: isCat
                    ? _deleteCatMedication
                    : _deleteMedication,
                onCreateBowelLog: isCat ? _createCatBowelLog : _createBowelLog,
                onDeleteBowelLog: isCat
                    ? _deleteCatHealthLog
                    : _deleteHealthLog,
              ),
              _DashboardTab.reports => _ReportsTab(
                forecast: currentForecast,
                latestReport: currentLatestReport,
                visitReports: currentReports,
                onRefresh: _refreshShell,
                onRecalculate: isCat
                    ? _recalculateCatForecast
                    : _recalculateForecast,
                onGenerate: isCat ? _generateCatReport : _generateReport,
              ),
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        onDestinationSelected: (index) {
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

/// 로그인과 회원가입을 한 화면에서 전환해 처리하는 인증 화면입니다.
class _AuthScreen extends StatefulWidget {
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
  State<_AuthScreen> createState() => _AuthScreenState();
}

/// 인증 입력 컨트롤러와 제출 상태를 관리합니다.
class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController(text: 'demo@pawplan.kr');
  final _password = TextEditingController(text: 'password123');
  final _name = TextEditingController();
  bool _registerMode = false;
  String? _formError;

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  /// submit 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _submit() async {
    try {
      setState(() => _formError = null);
      if (_registerMode) {
        final name = _name.text.trim();
        if (name.isEmpty) {
          setState(() => _formError = '이름을 입력해주세요.');
          return;
        }
        await widget.onRegister(
          _email.text.trim(),
          _password.text.trim(),
          name,
        );
      } else {
        await widget.onLogin(_email.text.trim(), _password.text.trim());
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _formError = error.message);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!mounted) return;
      setState(() => _formError = '알 수 없는 오류가 발생했습니다.');
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('알 수 없는 오류가 발생했습니다.')));
    }
  }

  /// Auth Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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
                                if ((_formError ?? widget.error) != null) ...[
                                  const SizedBox(height: 14),
                                  Text(
                                    _formError ?? widget.error!,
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

/// 첫 반려견 또는 고양이 프로필을 입력받는 온보딩 화면입니다.
class _OnboardingScreen extends StatefulWidget {
  const _OnboardingScreen({
    required this.busy,
    required this.error,
    required this.onSubmit,
    this.hasDogs = false,
    this.hasCats = false,
  });

  final bool busy;
  final String? error;
  final bool hasDogs;
  final bool hasCats;
  final Future<void> Function({
    required String petType,
    required JsonMap petData,
    required List<JsonMap> conditions,
  })
  onSubmit;

  @override
  State<_OnboardingScreen> createState() => _OnboardingScreenState();
}

/// 온보딩 폼의 반려동물 유형, 생일, 체중 입력 상태를 관리합니다.
class _OnboardingScreenState extends State<_OnboardingScreen> {
  String _petType = 'dog';
  final _name = TextEditingController();
  final _breed = TextEditingController();
  final _birthDate = TextEditingController(
    text: DateFormat('yyyy-MM-dd').format(DateTime(2021, 4, 18)),
  );
  final _currentWeight = TextEditingController();

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _name.dispose();
    _breed.dispose();
    _birthDate.dispose();
    _currentWeight.dispose();
    super.dispose();
  }

  /// 날짜 선택기나 파일 선택기처럼 별도 UI에서 사용자가 고른 값을 폼 상태에 반영합니다.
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

  /// submit 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  Future<void> _submit() async {
    try {
      await widget.onSubmit(
        petType: _petType,
        petData: {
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

  /// Onboarding Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final isCat = _petType == 'cat';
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
                        Text(
                          isCat ? '반려묘를 등록해볼까요?' : '첫 반려견을 등록해볼까요?',
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '기본 프로필만 입력하면 바로 대시보드로 이동합니다.',
                          style: TextStyle(fontSize: 15, color: _textMuted),
                        ),
                        const SizedBox(height: 20),
                        SegmentedButton<String>(
                          segments: const [
                            ButtonSegment(value: 'dog', label: Text('🐕 강아지')),
                            ButtonSegment(value: 'cat', label: Text('🐈 고양이')),
                          ],
                          selected: {_petType},
                          onSelectionChanged: (sel) =>
                              setState(() => _petType = sel.first),
                          showSelectedIcon: false,
                        ),
                        const SizedBox(height: 20),
                        _SectionCard(
                          child: Column(
                            children: [
                              TextField(
                                controller: _name,
                                decoration: InputDecoration(
                                  labelText: isCat ? '고양이 이름' : '이름',
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: _breed,
                                decoration: InputDecoration(
                                  labelText: isCat ? '품종' : '견종',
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

/// 오늘 할 일, 보호자 협업, 빠른 기록 진입을 보여주는 메인 탭입니다.
class _TodayTab extends StatelessWidget {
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
    required this.onDeleteSchedule,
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
  final Future<void> Function(int scheduleId) onDeleteSchedule;
  final Future<void> Function(int scheduleId) onSkipSchedule;
  final Future<void> Function(int scheduleId) onCompleteSchedule;
  final Future<void> Function() onCreateHealthLog;
  final Future<void> Function() onCreateExpense;
  final Future<void> Function() onCreateMedicalVisit;

  /// Today Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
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
                    if (!canEditRecords)
                      const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 기록 수정은 owner/editor만 가능합니다.',
                      )
                    else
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
                            onDelete: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onDeleteSchedule(id);
                              return Future<void>.value();
                            },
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

/// 건강 로그, 지출, 병원 방문 기록을 한곳에서 조회하고 편집하는 탭입니다.
class _RecordsTab extends StatelessWidget {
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
    this.expenseStats,
  });

  final List<JsonMap> healthLogs;
  final List<JsonMap> expenses;
  final List<JsonMap> visits;
  final JsonMap? expenseStats;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function(JsonMap item) onEditHealth;
  final Future<void> Function(int id) onDeleteHealth;
  final Future<void> Function(JsonMap item) onEditExpense;
  final Future<void> Function(int id) onDeleteExpense;
  final Future<void> Function(JsonMap item) onEditVisit;
  final Future<void> Function(int id) onDeleteVisit;

  /// Records Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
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
              _RecordsSection(
                title: '지출',
                children: [
                  if (expenseStats != null) ...[
                    _ExpenseStatsSection(stats: expenseStats!),
                    const SizedBox(height: 12),
                  ],
                  if (expenses.isEmpty)
                    const _EmptyLine('지출 기록이 아직 없습니다.')
                  else
                    ...expenses.map(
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
                    ),
                ],
              ),
              const SizedBox(height: 16),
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

/// 체중 그래프, 배변 기록, 질환과 복약 현황을 보여주는 건강 탭입니다.
class _HealthTab extends StatelessWidget {
  const _HealthTab({
    required this.conditions,
    required this.medications,
    required this.healthLogs,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onCreateCondition,
    required this.onEditCondition,
    required this.onDeleteCondition,
    required this.onCreateMedication,
    required this.onEditMedication,
    required this.onDeleteMedication,
    required this.onCreateBowelLog,
    required this.onDeleteBowelLog,
    this.targetWeightKg,
  });

  final List<JsonMap> conditions;
  final List<JsonMap> medications;
  final List<JsonMap> healthLogs;
  final num? targetWeightKg;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onCreateCondition;
  final Future<void> Function(JsonMap item) onEditCondition;
  final Future<void> Function(int id) onDeleteCondition;
  final Future<void> Function() onCreateMedication;
  final Future<void> Function(JsonMap item) onEditMedication;
  final Future<void> Function(int id) onDeleteMedication;
  final Future<void> Function(String bowelType) onCreateBowelLog;
  final Future<void> Function(int id) onDeleteBowelLog;

  /// 배변 상태 빠른 입력 바텀시트를 열어 선택 즉시 건강 로그를 생성합니다.
  void _openBowelSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BowelTypeSheet(
        onSelect: (type) {
          Navigator.of(ctx).pop();
          onCreateBowelLog(type);
        },
      ),
    );
  }

  /// Health Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final bowelLogs =
        healthLogs.where((log) => log['logType'] == 'bowel').toList()
          ..sort(_compareByEventDateDesc);

    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _SectionCard(
                child: canEditRecords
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
                          _ActionPill(
                            key: const ValueKey('bowel-create-open'),
                            label: '배변 기록',
                            icon: Icons.water_drop_outlined,
                            color: _secondary,
                            onTap: () async => _openBowelSheet(context),
                          ),
                        ],
                      )
                    : const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 건강 정보 수정은 owner/editor만 가능합니다.',
                      ),
              ),
              const SizedBox(height: 16),
              _WeightGraph(
                healthLogs: healthLogs,
                targetWeightKg: targetWeightKg,
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '배변 기록',
                children: bowelLogs.isEmpty
                    ? const [_EmptyLine('배변 기록이 아직 없습니다.')]
                    : bowelLogs.map((item) {
                        final meta = item['metadata'] as JsonMap?;
                        final bowelType = meta?['bowelType'] as String?;
                        final isBlood = bowelType == 'blood';
                        final typeLabel = _bowelTypeLabels[bowelType] ?? '미확인';
                        final color = _bowelTypeColor(bowelType);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isBlood
                                ? _danger.withValues(alpha: 0.06)
                                : _surfaceSoft,
                            borderRadius: BorderRadius.circular(18),
                            border: isBlood
                                ? Border.all(
                                    color: _danger.withValues(alpha: 0.3),
                                  )
                                : null,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  typeLabel,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _formatDate(item['recordedAt'] as String?),
                                  style: const TextStyle(color: _textMuted),
                                ),
                              ),
                              if (isBlood)
                                const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.warning_amber_rounded,
                                    color: _danger,
                                    size: 18,
                                  ),
                                ),
                              if (canEditRecords)
                                GestureDetector(
                                  onTap: () {
                                    final id = _asInt(item['id']);
                                    if (id != null) onDeleteBowelLog(id);
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: _textMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }).toList(),
              ),
              const SizedBox(height: 16),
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

// ── 체중 그래프 ──────────────────────────────────────────────────────────────

class _WeightGraph extends StatefulWidget {
  const _WeightGraph({required this.healthLogs, this.targetWeightKg});

  final List<JsonMap> healthLogs;
  final num? targetWeightKg;

  @override
  State<_WeightGraph> createState() => _WeightGraphState();
}

/// 체중 그래프의 조회 기간 필터와 표시할 포인트를 계산합니다.
class _WeightGraphState extends State<_WeightGraph> {
  int _rangeDays = 30;

  /// 선택된 기간 안에 들어오는 체중 포인트만 날짜순으로 정렬합니다.
  List<MapEntry<DateTime, double>> _filteredPoints() {
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: _rangeDays));
    return widget.healthLogs
        .where((log) {
          if (log['logType'] != 'weight') return false;
          final date = DateTime.tryParse(log['recordedAt'] as String? ?? '');
          return date != null && !date.isBefore(cutoff);
        })
        .map((log) {
          final date = DateTime.parse(log['recordedAt'] as String);
          final value = _asNum(log['valueNumeric'])?.toDouble() ?? 0.0;
          return MapEntry(date, value);
        })
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
  }

  /// Weight Graph State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final points = _filteredPoints();
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '체중 변화',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final entry in [(30, '30일'), (90, '3개월'), (180, '6개월')])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _rangeDays == entry.$1,
                    onSelected: (_) => setState(() => _rangeDays = entry.$1),
                    visualDensity: VisualDensity.compact,
                    selectedColor: _health.withValues(alpha: 0.2),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      color: _rangeDays == entry.$1 ? _health : _textMuted,
                      fontWeight: _rangeDays == entry.$1
                          ? FontWeight.w700
                          : FontWeight.normal,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (points.isEmpty)
            const _EmptyLine('체중 기록이 없습니다. 건강 로그에서 weight 타입으로 추가해주세요.')
          else
            SizedBox(
              height: 160,
              child: CustomPaint(
                painter: _WeightChartPainter(
                  points: points,
                  targetKg: widget.targetWeightKg?.toDouble(),
                ),
                size: const Size(double.infinity, 160),
              ),
            ),
          if (widget.targetWeightKg != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 20,
                  height: 1.5,
                  color: _expense.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 6),
                Text(
                  '목표 ${widget.targetWeightKg!.toStringAsFixed(1)}kg',
                  style: const TextStyle(fontSize: 11, color: _textMuted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 체중 포인트와 선형 그래프를 Canvas에 직접 렌더링합니다.
class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter({required this.points, this.targetKg});

  final List<MapEntry<DateTime, double>> points;
  final double? targetKg;

  static const _leftPad = 40.0;
  static const _rightPad = 8.0;
  static const _topPad = 12.0;
  static const _bottomPad = 20.0;

  /// 차트나 커스텀 그래픽을 캔버스 좌표계에 맞춰 직접 그립니다.
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final chartW = size.width - _leftPad - _rightPad;
    final chartH = size.height - _topPad - _bottomPad;

    final values = points.map((e) => e.value).toList();
    if (targetKg != null) values.add(targetKg!);
    final minVal = values.reduce((a, b) => a < b ? a : b);
    final maxVal = values.reduce((a, b) => a > b ? a : b);
    final range = (maxVal - minVal).clamp(0.5, double.infinity);
    final yMin = minVal - range * 0.15;
    final yMax = maxVal + range * 0.15;
    final yRange = yMax - yMin;

    final startMs = points.first.key.millisecondsSinceEpoch.toDouble();
    final endMs = points.last.key.millisecondsSinceEpoch.toDouble();
    final xRange = (endMs - startMs).clamp(1.0, double.infinity);

    /// 날짜 값을 그래프의 가로 좌표로 환산합니다.
    double toX(DateTime d) {
      if (points.length == 1) return _leftPad + chartW / 2;
      return _leftPad + (d.millisecondsSinceEpoch - startMs) / xRange * chartW;
    }

    /// 체중 값을 그래프의 세로 좌표로 환산합니다.
    double toY(double val) {
      return _topPad + chartH - (val - yMin) / yRange * chartH;
    }

    final gridPaint = Paint()
      ..color = const Color(0xFFE7CEC3).withValues(alpha: 0.5)
      ..strokeWidth = 0.5;
    for (int i = 0; i <= 3; i++) {
      final y = _topPad + chartH / 3 * i;
      canvas.drawLine(
        Offset(_leftPad, y),
        Offset(_leftPad + chartW, y),
        gridPaint,
      );
    }

    if (targetKg != null) {
      final ty = toY(targetKg!);
      final dashPaint = Paint()
        ..color = const Color(0xFFE3B65C).withValues(alpha: 0.8)
        ..strokeWidth = 1.5;
      double x = _leftPad;
      while (x < _leftPad + chartW) {
        final x2 = (x + 5).clamp(0.0, _leftPad + chartW);
        canvas.drawLine(Offset(x, ty), Offset(x2, ty), dashPaint);
        x += 9;
      }
    }

    final linePaint = Paint()
      ..color = const Color(0xFF7BA7CC)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = toX(points[i].key);
      final y = toY(points[i].value);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, linePaint);

    final dotFill = Paint()
      ..color = const Color(0xFF7BA7CC)
      ..style = PaintingStyle.fill;
    final dotBorder = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.fill;
    for (final p in points) {
      final x = toX(p.key);
      final y = toY(p.value);
      canvas.drawCircle(Offset(x, y), 4.0, dotBorder);
      canvas.drawCircle(Offset(x, y), 2.5, dotFill);
    }

    final tp = TextPainter(textDirection: ui.TextDirection.ltr);
    for (int i = 0; i <= 3; i++) {
      final val = yMax - (yRange / 3) * i;
      tp.text = TextSpan(
        text: val.toStringAsFixed(1),
        style: const TextStyle(color: Color(0xFF6D5D57), fontSize: 9),
      );
      tp.layout();
      tp.paint(canvas, Offset(0, _topPad + chartH / 3 * i - 5));
    }
  }

  /// 차트 입력 데이터가 바뀌었을 때만 다시 그리도록 이전 painter와 비교합니다.
  @override
  bool shouldRepaint(_WeightChartPainter old) =>
      old.points != points || old.targetKg != targetKg;
}

// ── 지출 통계 섹션 ───────────────────────────────────────────────────────────

class _ExpenseStatsSection extends StatelessWidget {
  const _ExpenseStatsSection({required this.stats});

  final JsonMap stats;

  /// Expense Stats Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final today = _asNum(stats['today']) ?? 0;
    final thisWeek = _asNum(stats['thisWeek']) ?? 0;
    final thisMonth = _asNum(stats['thisMonth']) ?? 0;
    final byCategory = _jsonMapList(stats['byCategory']);
    final monthlyTotals = _jsonMapList(stats['monthlyTotals']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _expense.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '지출 통계',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ExpenseStatCell(label: '오늘', value: _won(today)),
              ),
              Expanded(
                child: _ExpenseStatCell(label: '이번주', value: _won(thisWeek)),
              ),
              Expanded(
                child: _ExpenseStatCell(label: '이번달', value: _won(thisMonth)),
              ),
            ],
          ),
          if (byCategory.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '카테고리별 (이번달)',
              style: TextStyle(fontSize: 11, color: _textMuted),
            ),
            const SizedBox(height: 6),
            ...byCategory.take(5).map((cat) {
              final catKey = cat['category'] as String? ?? '';
              final label = _expenseCategoryLabels[catKey] ?? catKey;
              final ratio = (_asNum(cat['ratio']) ?? 0.0).toDouble().clamp(
                0.0,
                1.0,
              );
              final amount = _asNum(cat['amount']) ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(
                        label,
                        style: const TextStyle(fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: ratio,
                          backgroundColor: const Color(
                            0xFFE7CEC3,
                          ).withValues(alpha: 0.5),
                          color: _expense,
                          minHeight: 6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _won(amount),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (monthlyTotals.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '최근 3개월',
              style: TextStyle(fontSize: 11, color: _textMuted),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 72,
              child: _MonthlyBarChart(months: monthlyTotals),
            ),
          ],
        ],
      ),
    );
  }
}

/// 지출 통계 카드 안에서 하나의 금액 지표를 표시합니다.
class _ExpenseStatCell extends StatelessWidget {
  const _ExpenseStatCell({required this.label, required this.value});

  final String label;
  final String value;

  /// Expense Stat Cell 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: _textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// 월별 지출 금액을 비교 가능한 막대 차트로 표현합니다.
class _MonthlyBarChart extends StatelessWidget {
  const _MonthlyBarChart({required this.months});

  final List<JsonMap> months;

  /// Monthly Bar Chart 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final amounts = months
        .map((m) => _asNum(m['amount'])?.toDouble() ?? 0.0)
        .toList();
    final maxAmt = amounts.fold(0.0, (a, b) => a > b ? a : b);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < months.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    _won(amounts[i]),
                    style: const TextStyle(fontSize: 9, color: _textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 3),
                  Container(
                    height: maxAmt > 0
                        ? (amounts[i] / maxAmt * 40).clamp(3.0, 40.0)
                        : 3.0,
                    decoration: BoxDecoration(
                      color: _expense.withValues(
                        alpha:
                            0.5 + 0.5 * i / (months.length - 1).clamp(1, 999),
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${months[i]['month']}월',
                    style: const TextStyle(fontSize: 10, color: _textMuted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ── 배변 타입 선택 바텀시트 ──────────────────────────────────────────────────

class _BowelTypeSheet extends StatelessWidget {
  const _BowelTypeSheet({required this.onSelect});

  final void Function(String type) onSelect;

  /// Bowel Type Sheet 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '배변 상태 선택',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            ...(_bowelTypeLabels.entries.map((entry) {
              final color = _bowelTypeColor(entry.key);
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => onSelect(entry.key),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        entry.value,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontSize: 16,
                        ),
                      ),
                      if (entry.key == 'blood') ...[
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: _danger,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          '수의사 상담 권장',
                          style: TextStyle(fontSize: 12, color: _danger),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            })),
          ],
        ),
      ),
    );
  }
}

// ── ReportsTab ───────────────────────────────────────────────────────────────

class _ReportsTab extends StatelessWidget {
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

  /// Reports Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final basic = forecast?['basic'] as JsonMap?;
    final explanation = basic?['explanation'] as JsonMap?;
    final insights = _jsonMapList(explanation?['insights']);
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

/// 반려견 프로필을 생성하거나 수정하는 전체 화면 에디터입니다.
class _DogEditorScreen extends StatefulWidget {
  const _DogEditorScreen({
    required this.dog,
    required this.onSave,
    this.title = '프로필 수정',
    this.submitLabel = '저장',
    this.breedLabel = '견종',
  });

  final JsonMap dog;
  final Future<void> Function(JsonMap payload, {Uint8List? avatarBytes}) onSave;
  final String title;
  final String submitLabel;
  final String breedLabel;

  @override
  State<_DogEditorScreen> createState() => _DogEditorScreenState();
}

/// 반려견 프로필 폼 컨트롤러와 저장 콜백을 관리합니다.
class _DogEditorScreenState extends State<_DogEditorScreen> {
  late final TextEditingController _name;
  late final TextEditingController _currentWeight;
  late final TextEditingController _breed;
  late final TextEditingController _notes;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.dog['name'] as String? ?? '');
    _currentWeight = TextEditingController(
      text: _asNum(widget.dog['currentWeightKg'])?.toString() ?? '',
    );
    _breed = TextEditingController(text: widget.dog['breed'] as String? ?? '');
    _notes = TextEditingController(text: widget.dog['notes'] as String? ?? '');
  }

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _name.dispose();
    _currentWeight.dispose();
    _breed.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    try {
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

  /// Dog Editor Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return _EditorScaffold(
      title: widget.title,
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
            decoration: InputDecoration(labelText: widget.breedLabel),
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
              child: Text(widget.submitLabel),
            ),
          ),
        ],
      ),
    );
  }
}

/// 케어 일정의 유형, 날짜, 반복, 알림, 담당자를 입력받는 에디터입니다.
class _ScheduleEditorScreen extends StatefulWidget {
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
  State<_ScheduleEditorScreen> createState() => _ScheduleEditorScreenState();
}

/// 케어 일정 폼 상태를 초기화하고 저장 시 API 요청 payload로 변환합니다.
class _ScheduleEditorScreenState extends State<_ScheduleEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _dueDate;
  late final TextEditingController _repeatCycleDays;
  String _scheduleType = 'medication';
  String _priority = 'medium';
  int? _assignedToUserId;
  bool _reminderEnabled = true;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _dueDate.dispose();
    _repeatCycleDays.dispose();
    super.dispose();
  }

  /// 날짜 선택기나 파일 선택기처럼 별도 UI에서 사용자가 고른 값을 폼 상태에 반영합니다.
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

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    try {
      final repeatCycleDays = int.tryParse(_repeatCycleDays.text.trim());
      if (widget.existing == null) {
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

  /// Schedule Editor Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 체중, 증상, 배변 등 건강 로그를 생성하거나 수정하는 에디터입니다.
class _HealthLogEditorScreen extends StatefulWidget {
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
  State<_HealthLogEditorScreen> createState() => _HealthLogEditorScreenState();
}

/// 건강 로그 입력값과 민감 기록 토글 상태를 관리합니다.
class _HealthLogEditorScreenState extends State<_HealthLogEditorScreen> {
  late final TextEditingController _title;
  late final TextEditingController _value;
  late final TextEditingController _memo;
  bool _isSensitive = false;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _title.dispose();
    _value.dispose();
    _memo.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    try {
      if (widget.existing == null) {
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

  /// Health Log Editor Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 지출 금액, 카테고리, 결제처, 메모를 입력받는 에디터입니다.
class _ExpenseEditorScreen extends StatefulWidget {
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
  State<_ExpenseEditorScreen> createState() => _ExpenseEditorScreenState();
}

/// 지출 폼을 검증하고 서버에 전달할 payload를 구성합니다.
class _ExpenseEditorScreenState extends State<_ExpenseEditorScreen> {
  late final TextEditingController _amount;
  late final TextEditingController _vendor;
  late final TextEditingController _memo;
  late String _category;
  bool _isSensitive = false;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _amount.dispose();
    _vendor.dispose();
    _memo.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    final amount = num.tryParse(_amount.text.trim());
    if (amount == null) return;

    try {
      if (widget.existing == null) {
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

  /// Expense Editor Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 병원 방문 정보와 연결 비용을 함께 입력받는 에디터입니다.
class _MedicalVisitEditorScreen extends StatefulWidget {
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
  State<_MedicalVisitEditorScreen> createState() =>
      _MedicalVisitEditorScreenState();
}

/// 병원 방문 폼과 선택적 비용 생성 필드를 관리합니다.
class _MedicalVisitEditorScreenState extends State<_MedicalVisitEditorScreen> {
  late final TextEditingController _hospital;
  late final TextEditingController _symptoms;
  late final TextEditingController _diagnosis;
  late final TextEditingController _treatment;
  late final TextEditingController _expense;
  bool _isSensitive = false;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _hospital.dispose();
    _symptoms.dispose();
    _diagnosis.dispose();
    _treatment.dispose();
    _expense.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    try {
      if (widget.existing == null) {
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

  /// Medical Visit Editor Screen State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 질환 유형, 심각도, 상태, 민감 여부를 입력하는 바텀시트입니다.
class _ConditionEditorSheet extends StatefulWidget {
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
  State<_ConditionEditorSheet> createState() => _ConditionEditorSheetState();
}

/// 질환 편집 시트의 선택값과 저장 payload를 관리합니다.
class _ConditionEditorSheetState extends State<_ConditionEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _notes;
  String _type = 'chronic';
  String _severity = 'medium';
  String _status = 'active';

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    final diagnosedOn =
        _dateInput(widget.existing?['diagnosedOn'] as String?) ??
        DateFormat('yyyy-MM-dd').format(DateTime.now());
    try {
      if (widget.existing == null) {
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

  /// Condition Editor Sheet State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 복약 이름, 용량, 주기, 처방 병원과 활성 상태를 입력하는 바텀시트입니다.
class _MedicationEditorSheet extends StatefulWidget {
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
  State<_MedicationEditorSheet> createState() => _MedicationEditorSheetState();
}

/// 복약 편집 시트의 입력 컨트롤러와 활성 토글 상태를 관리합니다.
class _MedicationEditorSheetState extends State<_MedicationEditorSheet> {
  late final TextEditingController _name;
  late final TextEditingController _dosage;
  late final TextEditingController _frequency;
  late final TextEditingController _prescribedBy;
  bool _active = true;

  /// 위젯이 처음 생성될 때 기존 데이터와 입력 컨트롤러의 초기값을 채웁니다.
  @override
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

  /// 화면 종료 시 TextEditingController 등 점유한 리소스를 정리합니다.
  @override
  void dispose() {
    _name.dispose();
    _dosage.dispose();
    _frequency.dispose();
    _prescribedBy.dispose();
    super.dispose();
  }

  /// 편집 폼의 입력값을 검증한 뒤 생성 또는 수정 콜백으로 전달합니다.
  Future<void> _save() async {
    final startedOn =
        _dateInput(widget.existing?['startedOn'] as String?) ??
        DateFormat('yyyy-MM-dd').format(DateTime.now());
    try {
      if (widget.existing == null) {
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

  /// Medication Editor Sheet State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 탭 콘텐츠가 작은 화면에서도 자연스럽게 스크롤되도록 공통 여백을 제공합니다.
class _ScrollableTab extends StatelessWidget {
  const _ScrollableTab({required this.onRefresh, required this.slivers});

  final Future<void> Function() onRefresh;
  final List<Widget> slivers;

  /// Scrollable Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 선택된 반려동물의 핵심 상태와 빠른 작업을 강조하는 상단 카드입니다.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.dog, required this.onOpenProfile});

  final JsonMap? dog;
  final Future<void> Function() onOpenProfile;

  /// Hero Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 공동 보호자 목록과 최근 활동을 한 카드 안에 정리해 보여줍니다.
class _FamilyCollaborationPanel extends StatelessWidget {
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

  /// Family Collaboration Panel 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 개별 케어 일정의 상태, 담당자, 완료/건너뛰기 액션을 표시합니다.
class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.item,
    required this.canEdit,
    required this.onEdit,
    required this.onDelete,
    required this.onSkip,
    required this.onComplete,
  });

  final JsonMap item;
  final bool canEdit;
  final Future<void> Function() onEdit;
  final Future<void> Function() onDelete;
  final Future<void> Function() onSkip;
  final Future<void> Function() onComplete;

  /// Schedule Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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
                PopupMenuButton<String>(
                  key: ValueKey('schedule-menu-$id'),
                  onSelected: (value) async {
                    if (value == 'edit') {
                      await onEdit();
                      return;
                    }
                    if (value == 'delete') {
                      final confirmed = await _confirmDeleteSchedule(context);
                      if (confirmed) await onDelete();
                    }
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

/// 시스템이 생성한 기본 케어 플랜의 출처와 개수를 요약합니다.
class _CarePlanOverview extends StatelessWidget {
  const _CarePlanOverview({required this.schedules});

  final List<JsonMap> schedules;

  /// Care Plan Overview 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 카드 내부에서 상태값을 작게 강조하는 재사용 배지입니다.
class _InlineStatusBadge extends StatelessWidget {
  const _InlineStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  /// Inline Status Badge 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 민감 기록 저장 여부를 설명과 함께 전환하는 공통 스위치입니다.
class _SensitiveSwitch extends StatelessWidget {
  const _SensitiveSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Sensitive Switch 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 기록 탭에서 섹션 제목, 비어 있음 문구, 기록 카드 목록을 묶습니다.
class _RecordsSection extends StatelessWidget {
  const _RecordsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  /// Records Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 수정과 삭제 메뉴를 가진 단일 기록 카드입니다.
class _MenuRecordCard extends StatelessWidget {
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

  /// Menu Record Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 리포트와 대시보드에서 공통으로 쓰는 얇은 테두리 섹션 카드입니다.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  /// Section Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 아이콘과 라벨을 함께 표시하는 작은 액션 버튼입니다.
class _ActionPill extends StatelessWidget {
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

  /// Action Pill 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 대시보드의 짧은 상태 수치를 칩 형태로 보여줍니다.
class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  /// Stat Chip 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 비용 예측 상세 목록에서 한 행을 표현하는 화면용 값 객체입니다.
class _ForecastBreakdownEntry {
  const _ForecastBreakdownEntry({required this.label, required this.value});

  final String label;
  final String value;
}

/// 비용 예측의 카테고리별 금액 근거를 리스트로 표시합니다.
class _ForecastBreakdownList extends StatelessWidget {
  const _ForecastBreakdownList({required this.entries});

  final List<_ForecastBreakdownEntry> entries;

  /// Forecast Breakdown List 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 예측 엔진이 만든 주요 인사이트 목록을 렌더링합니다.
class _ForecastInsightList extends StatelessWidget {
  const _ForecastInsightList({required this.insights});

  final List<JsonMap> insights;

  /// Forecast Insight List 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 인사이트 하나의 심각도, 제목, 설명, 권장 액션을 표시합니다.
class _ForecastInsightTile extends StatelessWidget {
  const _ForecastInsightTile({required this.insight});

  final JsonMap insight;

  /// Forecast Insight Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 병원 방문 전 확인할 최근 변화, 질문, 누락 기록 요약을 보여줍니다.
class _VisitReportSummaryCard extends StatelessWidget {
  const _VisitReportSummaryCard({
    required this.report,
    required this.summary,
    required this.share,
  });

  final JsonMap report;
  final JsonMap? summary;
  final JsonMap? share;

  /// Visit Report Summary Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 리포트 탭에서 제목과 항목 리스트를 공통 형식으로 표시합니다.
class _ReportListSection extends StatelessWidget {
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

  /// Report List Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 리포트 목록 안의 단일 항목을 아이콘과 보조 문구로 표현합니다.
class _ReportListTile extends StatelessWidget {
  const _ReportListTile({
    required this.title,
    required this.body,
    this.trailing,
  });

  final String title;
  final String body;
  final String? trailing;

  /// Report List Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 짧은 리포트 항목을 빽빽하게 나열할 때 쓰는 압축 섹션입니다.
class _ReportCompactSection extends StatelessWidget {
  const _ReportCompactSection({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  /// Report Compact Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 예측 신뢰도, 나이 단계, 주요 비용 동인을 설명하는 카드입니다.
class _ForecastExplanationCard extends StatelessWidget {
  const _ForecastExplanationCard({
    required this.explanation,
    required this.forecast,
  });

  final JsonMap explanation;
  final JsonMap? forecast;

  /// Forecast Explanation Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 예측 동인 하나의 금액 영향과 근거 문장을 보여줍니다.
class _ForecastDriverTile extends StatelessWidget {
  const _ForecastDriverTile({required this.driver});

  final JsonMap driver;

  /// Forecast Driver Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 짧은 설명이나 상태값을 강조하는 공통 알약형 라벨입니다.
class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label});

  final String label;

  /// Info Pill 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 데이터가 없을 때 섹션 높이를 유지하며 빈 상태 문구를 표시합니다.
class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);

  final String text;

  /// Empty Line 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(color: _textMuted)),
    );
  }
}

/// 날짜 값과 선택 액션을 동일한 형태로 제공하는 입력 타일입니다.
class _DateTile extends StatelessWidget {
  const _DateTile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  /// Date Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 전체 화면 에디터의 앱바, 본문, 저장 버튼 배치를 통일합니다.
class _EditorScaffold extends StatelessWidget {
  const _EditorScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  /// Editor Scaffold 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 바텀시트 에디터의 제목, 본문, 액션 영역을 공통으로 구성합니다.
class _EditorSheet extends StatelessWidget {
  const _EditorSheet({required this.title, required this.child});

  final String title;
  final Widget child;

  /// Editor Sheet 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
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

/// 기록 저장 성공 후 사용자가 확인할 수 있는 짧은 완료 다이얼로그를 표시합니다.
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

/// 케어 일정 삭제는 되돌릴 수 없으므로 실행 전에 사용자 확인을 받습니다.
Future<bool> _confirmDeleteSchedule(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('일정을 삭제할까요?'),
        content: const Text('삭제한 일정은 다시 복구할 수 없습니다. 반복 일정이라면 이 회차만 삭제됩니다.'),
        actions: [
          TextButton(
            key: const ValueKey('schedule-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('schedule-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            child: const Text('삭제'),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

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

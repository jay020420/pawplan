part of '../../main.dart';

/// 앱 루트가 부팅, 인증, 온보딩, 실제 셸 중 어떤 화면을 보여줄지 나타냅니다.
enum _RootPhase { booting, auth, onboarding, shell }

/// 하단 내비게이션에서 선택 가능한 주요 대시보드 탭을 정의합니다.
enum _DashboardTab { today, records, health, reports }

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
  final List<CareSchedule> _schedules = [];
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
  final List<CareSchedule> _catSchedules = [];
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
        ..addAll(
          (results[1] as List<CareSchedule>)..sort(_compareScheduleDate),
        );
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
        ..addAll(
          (results[1] as List<CareSchedule>)..sort(_compareScheduleDate),
        );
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

  /// delete Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  /// 반려견 일정 삭제 후 서버가 다시 계산한 오늘 일정과 케어 플랜 상태를 화면에 반영합니다.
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

  /// delete Cat Schedule 처리 흐름을 한곳에 모아 화면 상태와 서버 데이터를 일관되게 유지합니다.
  /// 반려묘 일정 삭제 후 현재 선택된 고양이의 대시보드만 다시 불러옵니다.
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

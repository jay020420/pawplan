part of '../../main.dart';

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
      final title = _title.text.trim();
      if (title.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('제목을 입력해 주세요.')));
        return;
      }

      if (widget.existing == null) {
        await widget.onCreate(
          logType: 'symptom',
          title: title,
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
          title: title,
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

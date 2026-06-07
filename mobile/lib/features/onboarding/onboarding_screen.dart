part of '../../main.dart';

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

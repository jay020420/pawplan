part of '../../main.dart';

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

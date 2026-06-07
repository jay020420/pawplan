part of 'api_client.dart';

/// 인증과 계정 조회 API를 ApiClient facade에 붙이는 기능 mixin입니다.
mixin AccountApi on ApiClientCore {
  /// 이메일, 비밀번호, 이름으로 신규 계정을 생성합니다.
  Future<User> register({
    required String email,
    required String password,
    required String name,
  }) {
    return _dto<User>(
      'POST',
      '/auth/register',
      User.fromJson,
      body: {'email': email, 'password': password, 'name': name},
    );
  }

  /// 로그인 성공 응답에서 액세스 토큰을 꺼내 이후 요청에 재사용합니다.
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final data = await _request<JsonMap>(
      'POST',
      '/auth/login',
      body: {'email': email, 'password': password},
    );
    _accessToken = data['accessToken'] as String?;
    return AuthSession.fromJson(data);
  }

  /// 현재 액세스 토큰에 해당하는 사용자 프로필을 조회합니다.
  Future<User> me() {
    return _dto<User>('GET', '/auth/me', User.fromJson);
  }
}

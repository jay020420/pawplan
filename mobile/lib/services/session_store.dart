// 이 파일은 로그인 세션과 API 주소 같은 앱 실행 상태를 안전하게 저장하고 불러옵니다.
// 보안 저장소를 통해 토큰을 유지해 앱 재실행 후에도 사용자가 다시 로그인하지 않도록 돕습니다.
// 저장 키를 바꾸면 기존 설치 사용자의 세션 복원 동작이 달라질 수 있습니다.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// 로그인 토큰을 Flutter secure storage에 저장하는 작은 저장소 래퍼입니다.
// 테스트나 웹 실행처럼 보안 저장소를 쓰기 어려운 환경에서는 enabled=false로 조용히 비활성화할 수 있습니다.
class SessionStore {
  // 안전 저장소 구현과 사용 여부를 받아 세션 저장소를 구성합니다.
  // 실제 앱은 FlutterSecureStorage를 쓰고, 테스트나 제한 환경은 enabled=false로 부작용 없이 실행할 수 있습니다.
  SessionStore({FlutterSecureStorage? secureStorage, bool enabled = true})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage(),
      _enabled = enabled;

  static const _tokenKey = 'pawplan_access_token';

  final FlutterSecureStorage _secureStorage;
  final bool _enabled;

  // 앱 시작 시 저장된 access token을 복원합니다.
  // 저장소 접근 실패는 로그인 화면으로 자연스럽게 돌아가도록 null로 처리합니다.
  Future<String?> readToken() async {
    if (!_enabled) return null;
    try {
      return await _secureStorage.read(key: _tokenKey);
    } catch (_) {
      return null;
    }
  }

  // 로그인 성공 후 access token을 안전 저장소에 기록합니다.
  // 실패해도 현재 메모리 세션은 유지될 수 있으므로 예외를 화면까지 전파하지 않습니다.
  Future<void> saveToken(String token) async {
    if (!_enabled) return;
    try {
      await _secureStorage.write(key: _tokenKey, value: token);
    } catch (_) {
      return;
    }
  }

  // 로그아웃이나 토큰 만료 시 저장된 세션을 제거합니다.
  // 삭제 실패도 앱 사용을 막을 정도의 오류가 아니므로 조용히 무시합니다.
  Future<void> clear() async {
    if (!_enabled) return;
    try {
      await _secureStorage.delete(key: _tokenKey);
    } catch (_) {
      return;
    }
  }
}

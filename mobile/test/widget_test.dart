// 이 파일은 Flutter 위젯 테스트의 기본 진입점으로 앱이 최소한 렌더링되는지 확인합니다.
// 복잡한 사용자 흐름보다 테스트 환경에서 앱 루트가 깨지지 않는지 보는 가벼운 안전망입니다.
// 앱 초기 화면 조건이 바뀌면 이 테스트의 기대 상태도 함께 맞춰야 합니다.

import 'package:flutter_test/flutter_test.dart';
import 'package:pawplan_mobile/api/api_client.dart';
import 'package:pawplan_mobile/main.dart';
import 'package:pawplan_mobile/services/local_notification_service.dart';
import 'package:pawplan_mobile/services/session_store.dart';

// 앱이 인증 전 상태에서 로그인 화면을 먼저 보여주는지 검증하는 위젯 테스트 진입점입니다.
// 실제 네트워크 의존성 없이 기본 앱 구조가 깨지지 않았는지 빠르게 확인합니다.
void main() {
  // 저장된 세션이 없는 첫 실행 상태를 검증합니다.
  // API와 알림, 세션 저장소를 비활성/테스트용 의존성으로 넣어 앱 루트가 로그인 화면으로 안정적으로 내려오는지 봅니다.
  testWidgets('shows auth screen first', (tester) async {
    await tester.pumpWidget(
      PawPlanApp(
        apiClient: ApiClient(baseUrl: 'http://localhost:4000/api/v1'),
        notifications: LocalNotificationService(enabled: false),
        sessionStore: SessionStore(enabled: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('PawPlan'), findsOneWidget);
    expect(find.text('로그인'), findsWidgets);
  });
}

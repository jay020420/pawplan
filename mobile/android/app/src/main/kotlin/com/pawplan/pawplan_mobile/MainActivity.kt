// 이 파일은 Android에서 Flutter 화면을 띄우기 위한 네이티브 Activity 진입점입니다.
// 현재는 Flutter 기본 Activity를 그대로 사용하며, Android 전용 기능을 붙일 때 이 경계가 시작점이 됩니다.
// 네이티브 채널이나 권한 처리를 추가하면 Flutter 쪽 호출 코드와 함께 맞춰야 합니다.

package com.pawplan.pawplan_mobile

import io.flutter.embedding.android.FlutterActivity

// FlutterActivity를 그대로 상속해 Android 앱 시작 시 Flutter 엔진과 Dart UI를 연결합니다.
// 네이티브 Android 기능이 필요해지면 이 클래스에 MethodChannel이나 권한 처리 코드를 추가합니다.
class MainActivity : FlutterActivity()

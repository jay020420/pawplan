import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/api_models.dart';

export '../models/api_models.dart';

part 'account_api.dart';
part 'cat_api.dart';
part 'dog_api.dart';

/// API 호출 실패 시 화면에 표시할 메시지와 서버 오류 코드를 함께 전달하는 예외입니다.
class ApiException implements Exception {
  ApiException(this.message, {this.code, this.statusCode});

  final String message;
  final String? code;
  final int? statusCode;

  /// 예외 객체가 스낵바나 로그에 바로 표시될 때 메시지만 보이도록 변환합니다.
  @override
  String toString() => message;
}

/// 기능별 API mixin이 HTTP transport와 DTO 변환 helper를 공유하도록 하는 내부 계약입니다.
abstract class ApiClientCore {
  String get baseUrl;
  http.Client get _http;
  String? get _accessToken;
  set _accessToken(String? token);

  Future<List<T>> _pagedDtoList<T extends ApiObject>(
    String path,
    T Function(JsonMap json) fromJson,
  );
  Future<List<T>> _dtoList<T extends ApiObject>(
    String path,
    T Function(JsonMap json) fromJson,
  );
  Future<T> _dto<T extends ApiObject>(
    String method,
    String path,
    T Function(JsonMap json) fromJson, {
    JsonMap? body,
  });
  Future<T?> _nullableDto<T extends ApiObject>(
    String method,
    String path,
    T Function(JsonMap json) fromJson, {
    JsonMap? body,
  });
  Future<T> _request<T>(String method, String path, {JsonMap? body});
  T _decodeResponse<T>(http.Response response);
}

/// Flutter 화면이 백엔드 REST API와 통신할 때 사용하는 단일 HTTP 클라이언트입니다.
class ApiClient extends ApiClientCore with AccountApi, DogApi, CatApi {
  ApiClient({String? baseUrl, http.Client? httpClient})
    : baseUrl = baseUrl ?? resolveDefaultApiBaseUrl(),
      _http = httpClient ?? http.Client();

  @override
  final String baseUrl;
  @override
  final http.Client _http;
  @override
  String? _accessToken;

  /// 액세스 토큰 보유 여부로 현재 세션이 인증 상태인지 알려줍니다.
  bool get isAuthenticated => _accessToken != null;

  /// 인증 요청 헤더에 넣을 현재 액세스 토큰을 노출합니다.
  String? get accessToken => _accessToken;

  /// 로그인이나 저장된 세션 복원 후 사용할 액세스 토큰을 메모리에 저장합니다.
  void setSessionToken(String? token) {
    _accessToken = token;
  }

  /// 로그아웃 또는 인증 만료 시 메모리에 남은 액세스 토큰을 제거합니다.
  void clearSession() {
    _accessToken = null;
  }

  // ─────────────────────────────────────────────────────────────────────────

  @override
  Future<List<T>> _pagedDtoList<T extends ApiObject>(
    String path,
    T Function(JsonMap json) fromJson,
  ) async {
    final data = await _request<JsonMap>('GET', path);
    return jsonList<T>(data['items'], fromJson);
  }

  @override
  Future<List<T>> _dtoList<T extends ApiObject>(
    String path,
    T Function(JsonMap json) fromJson,
  ) async {
    final data = await _request<List<dynamic>>('GET', path);
    return jsonList<T>(data, fromJson);
  }

  @override
  Future<T> _dto<T extends ApiObject>(
    String method,
    String path,
    T Function(JsonMap json) fromJson, {
    JsonMap? body,
  }) async {
    final data = await _request<JsonMap>(method, path, body: body);
    return fromJson(data);
  }

  @override
  Future<T?> _nullableDto<T extends ApiObject>(
    String method,
    String path,
    T Function(JsonMap json) fromJson, {
    JsonMap? body,
  }) async {
    final data = await _request<JsonMap?>(method, path, body: body);
    return data == null ? null : fromJson(data);
  }

  @override
  Future<T> _request<T>(String method, String path, {JsonMap? body}) async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/$'), '')}$path');
    final headers = <String, String>{
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (_accessToken != null) 'Authorization': 'Bearer $_accessToken',
    };

    late http.Response response;
    try {
      switch (method) {
        case 'GET':
          response = await _http.get(uri, headers: headers);
        case 'POST':
          response = await _http.post(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        case 'PATCH':
          response = await _http.patch(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        case 'DELETE':
          response = await _http.delete(
            uri,
            headers: headers,
            body: body == null ? null : jsonEncode(body),
          );
        default:
          throw ArgumentError('Unsupported method: $method');
      }
    } on http.ClientException {
      throw ApiException(
        'API 서버 연결에 실패했습니다. 백엔드 서버와 API 주소를 확인하세요. ($baseUrl)',
        code: 'NETWORK_ERROR',
      );
    }

    return _decodeResponse<T>(response);
  }

  @override
  T _decodeResponse<T>(http.Response response) {
    late JsonMap decoded;
    try {
      decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body) as JsonMap;
    } on FormatException {
      throw ApiException(
        'API 응답을 해석할 수 없습니다.',
        code: 'INVALID_RESPONSE',
        statusCode: response.statusCode,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded['error'] as JsonMap?;
      throw ApiException(
        error?['message'] as String? ?? 'API request failed',
        code: error?['code'] as String?,
        statusCode: response.statusCode,
      );
    }

    if (decoded['success'] != true) {
      throw ApiException(
        'Unexpected API response',
        statusCode: response.statusCode,
      );
    }

    return decoded['data'] as T;
  }
}

/// 플랫폼별 네트워크 환경에 맞는 기본 백엔드 API 주소를 결정합니다.
String resolveDefaultApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL');
  if (configured.isNotEmpty) {
    return configured;
  }

  final hostRunsOnDeveloperMachine =
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;

  return hostRunsOnDeveloperMachine
      ? 'http://localhost:4000/api/v1'
      : 'http://10.0.2.2:4000/api/v1';
}

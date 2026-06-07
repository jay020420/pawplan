part of '../main.dart';

/// PawPlan 모바일 UI의 색상 토큰과 서버 코드 라벨 맵을 모은 파일입니다.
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

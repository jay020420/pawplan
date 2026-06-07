part of '../main.dart';

/// 기록 저장 성공 후 사용자가 확인할 수 있는 짧은 완료 다이얼로그를 표시합니다.
Future<void> _showRecordSavedDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('기록이 저장되었어요'),
        content: const Text('대시보드로 돌아가서 새 기록을 확인할까요?'),
        actions: [
          TextButton(
            key: const ValueKey('record-success-primary'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('계속 입력'),
          ),
          FilledButton(
            key: const ValueKey('record-success-secondary'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('대시보드로'),
          ),
        ],
      );
    },
  );
}

/// 일정 삭제는 복구 API가 없으므로 반려견/반려묘 모두 같은 확인 문구를 사용합니다.
Future<bool> _confirmDeleteSchedule(BuildContext context) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('일정을 삭제할까요?'),
        content: const Text('삭제한 일정은 다시 복구할 수 없습니다.'),
        actions: [
          TextButton(
            key: const ValueKey('schedule-delete-cancel'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('schedule-delete-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            child: const Text('삭제'),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

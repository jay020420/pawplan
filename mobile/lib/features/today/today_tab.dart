part of '../../main.dart';

/// 오늘 할 일, 보호자 협업, 빠른 기록 진입을 보여주는 메인 탭입니다.
class _TodayTab extends StatelessWidget {
  const _TodayTab({
    required this.dog,
    required this.dashboard,
    required this.access,
    required this.members,
    required this.activity,
    required this.schedules,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onOpenProfile,
    required this.onCreateSchedule,
    required this.onEditSchedule,
    required this.onDeleteSchedule,
    required this.onSkipSchedule,
    required this.onCompleteSchedule,
    required this.onCreateHealthLog,
    required this.onCreateExpense,
    required this.onCreateMedicalVisit,
  });

  final JsonMap? dog;
  final JsonMap? dashboard;
  final JsonMap access;
  final List<JsonMap> members;
  final List<JsonMap> activity;
  final List<JsonMap> schedules;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onOpenProfile;
  final Future<void> Function() onCreateSchedule;
  final Future<void> Function(JsonMap item) onEditSchedule;
  final Future<void> Function(int scheduleId) onDeleteSchedule;
  final Future<void> Function(int scheduleId) onSkipSchedule;
  final Future<void> Function(int scheduleId) onCompleteSchedule;
  final Future<void> Function() onCreateHealthLog;
  final Future<void> Function() onCreateExpense;
  final Future<void> Function() onCreateMedicalVisit;

  /// Today Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final todaySchedules =
        (dashboard?['todaySchedules'] as List<dynamic>?)?.cast<JsonMap>() ??
        schedules;

    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _HeroCard(dog: dog, onOpenProfile: onOpenProfile),
              const SizedBox(height: 16),
              _FamilyCollaborationPanel(
                access: access,
                members: members,
                schedules: todaySchedules,
                activity: activity,
                hiddenSensitiveCounts:
                    (dashboard?['collaboration']
                            as JsonMap?)?['hiddenSensitiveCounts']
                        as JsonMap?,
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '빠른 기록',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (!canEditRecords)
                      const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 기록 수정은 owner/editor만 가능합니다.',
                      )
                    else
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _ActionPill(
                            key: const ValueKey('today-create-health'),
                            label: '건강 기록',
                            icon: Icons.favorite_rounded,
                            color: _health,
                            onTap: onCreateHealthLog,
                          ),
                          _ActionPill(
                            key: const ValueKey('today-create-expense'),
                            label: '지출 기록',
                            icon: Icons.payments_outlined,
                            color: _expense,
                            onTap: onCreateExpense,
                          ),
                          _ActionPill(
                            key: const ValueKey('today-create-visit'),
                            label: '병원 기록',
                            icon: Icons.local_hospital_outlined,
                            color: _hospital,
                            onTap: onCreateMedicalVisit,
                          ),
                          _ActionPill(
                            key: const ValueKey('schedule-create-open'),
                            label: '일정 추가',
                            icon: Icons.add_task_rounded,
                            color: _primarySoft,
                            onTap: onCreateSchedule,
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '케어 플랜',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _CarePlanOverview(schedules: todaySchedules),
                    const SizedBox(height: 14),
                    if (todaySchedules.isEmpty)
                      const Text(
                        '예정된 일정이 없어요.',
                        style: TextStyle(color: _textMuted),
                      )
                    else
                      ...todaySchedules.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: _ScheduleCard(
                            item: item,
                            canEdit: canEditRecords,
                            onEdit: () => onEditSchedule(item),
                            onDelete: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onDeleteSchedule(id);
                              return Future<void>.value();
                            },
                            onSkip: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onSkipSchedule(id);
                              return Future<void>.value();
                            },
                            onComplete: () {
                              final id = _asInt(item['id']);
                              if (id != null) return onCompleteSchedule(id);
                              return Future<void>.value();
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

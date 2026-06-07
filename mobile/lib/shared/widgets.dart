part of '../main.dart';

/// 탭 콘텐츠가 작은 화면에서도 자연스럽게 스크롤되도록 공통 여백을 제공합니다.
class _ScrollableTab extends StatelessWidget {
  const _ScrollableTab({required this.onRefresh, required this.slivers});

  final Future<void> Function() onRefresh;
  final List<Widget> slivers;

  /// Scrollable Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: slivers,
      ),
    );
  }
}

/// 선택된 반려동물의 핵심 상태와 빠른 작업을 강조하는 상단 카드입니다.
class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.dog, required this.onOpenProfile});

  final JsonMap? dog;
  final Future<void> Function() onOpenProfile;

  /// Hero Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final breed = dog?['breed'] as String? ?? '';
    final weight = _asNum(dog?['currentWeightKg']);
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          colors: [Color(0xFFFFE9DD), Color(0xFFFFF3EB)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: const BoxDecoration(
                  color: _surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.pets_rounded,
                  color: _primary,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dog?['name'] as String? ?? '반려견',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (breed.isNotEmpty) breed,
                        if (weight != null) '${weight.toStringAsFixed(1)}kg',
                      ].join(' · '),
                      style: const TextStyle(color: _textMuted),
                    ),
                  ],
                ),
              ),
              FilledButton.tonal(
                key: const ValueKey('dog-profile-edit-open'),
                onPressed: onOpenProfile,
                child: const Text('프로필'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            '오늘 필요한 기록과 할 일을 빠르게 정리해두었어요.',
            style: TextStyle(height: 1.5, color: _textMuted),
          ),
        ],
      ),
    );
  }
}

/// 공동 보호자 목록과 최근 활동을 한 카드 안에 정리해 보여줍니다.
class _FamilyCollaborationPanel extends StatelessWidget {
  const _FamilyCollaborationPanel({
    required this.access,
    required this.members,
    required this.schedules,
    required this.activity,
    required this.hiddenSensitiveCounts,
  });

  final JsonMap access;
  final List<JsonMap> members;
  final List<JsonMap> schedules;
  final List<JsonMap> activity;
  final JsonMap? hiddenSensitiveCounts;

  /// Family Collaboration Panel 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final role = access['role'] as String? ?? 'viewer';
    final userId = _asInt(access['userId']);
    final assignedToMe = userId == null
        ? 0
        : schedules.where((item) {
            final carePlan = item['carePlan'] as JsonMap?;
            return _asInt(carePlan?['responsibleUserId']) == userId;
          }).length;
    final hiddenCount = _asInt(hiddenSensitiveCounts?['total']) ?? 0;

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '가족 협업',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _StatChip(label: '내 권한', value: _roleLabel(role)),
              _StatChip(label: '보호자', value: '${members.length}명'),
              _StatChip(label: '내 담당', value: '$assignedToMe개'),
              _StatChip(label: '숨김 기록', value: '$hiddenCount개'),
            ],
          ),
          if (activity.isNotEmpty) ...[
            const SizedBox(height: 14),
            ...activity
                .take(3)
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '${item['actorLabel'] ?? '가족'} · ${_activityActionLabel(item['action'] as String?)} · ${item['summary'] ?? ''}',
                      style: const TextStyle(color: _textMuted, height: 1.4),
                    ),
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

/// 개별 케어 일정의 상태, 담당자, 완료/건너뛰기 액션을 표시합니다.
class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.item,
    required this.canEdit,
    required this.onEdit,
    required this.onDelete,
    required this.onSkip,
    required this.onComplete,
  });

  final JsonMap item;
  final bool canEdit;
  final Future<void> Function() onEdit;
  final Future<void> Function() onDelete;
  final Future<void> Function() onSkip;
  final Future<void> Function() onComplete;

  /// Schedule Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final id = _asInt(item['id']);
    final carePlan = item['carePlan'] as JsonMap?;
    final failureStatus = carePlan?['failureStatus'] as String?;
    final typeLabel =
        carePlan?['typeLabel'] as String? ??
        _scheduleTypeLabels[item['scheduleType']] ??
        '돌봄';
    final responsibleLabel =
        carePlan?['responsibleLabel'] as String? ?? '담당자 미지정';
    final failureLabel = _careFailureLabel(failureStatus);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _surfaceBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item['title'] as String? ?? '일정',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            [
              typeLabel,
              _formatDate(item['dueDate'] as String?),
              responsibleLabel,
              item['description'] as String? ?? '',
            ].where((value) => value.isNotEmpty).join(' · '),
            style: const TextStyle(color: _textMuted, height: 1.5),
          ),
          if (failureLabel != null) ...[
            const SizedBox(height: 8),
            _InlineStatusBadge(
              label: failureLabel,
              color: _careFailureColor(failureStatus),
            ),
          ],
          const SizedBox(height: 12),
          if (canEdit)
            Row(
              children: [
                // 수정/삭제는 보조 작업이므로 메뉴에 묶고, 삭제는 선택 뒤 확인 다이얼로그로 한 번 더 막습니다.
                PopupMenuButton<String>(
                  key: ValueKey('schedule-menu-$id'),
                  onSelected: (value) async {
                    if (value == 'edit') {
                      await onEdit();
                      return;
                    }
                    if (value == 'delete') {
                      final confirmed = await _confirmDeleteSchedule(context);
                      if (confirmed) await onDelete();
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('수정')),
                    PopupMenuItem(value: 'delete', child: Text('삭제')),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(Icons.more_vert_rounded),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: ValueKey('schedule-skip-$id'),
                  onPressed: onSkip,
                  child: const Text('건너뛰기'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: ValueKey('schedule-complete-$id'),
                    onPressed: onComplete,
                    style: FilledButton.styleFrom(backgroundColor: _secondary),
                    child: const Text('완료'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 시스템이 생성한 기본 케어 플랜의 출처와 개수를 요약합니다.
class _CarePlanOverview extends StatelessWidget {
  const _CarePlanOverview({required this.schedules});

  final List<JsonMap> schedules;

  /// Care Plan Overview 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final overdueCount = schedules.where((item) {
      final carePlan = item['carePlan'] as JsonMap?;
      final status = carePlan?['failureStatus'] as String?;
      return status == 'overdue' || status == 'missed_repeated';
    }).length;
    final pushCandidateCount = schedules
        .where(
          (item) =>
              (item['carePlan'] as JsonMap?)?['delivery'] == 'push_candidate',
        )
        .length;
    final missingAssigneeCount = schedules.where((item) {
      final carePlan = item['carePlan'] as JsonMap?;
      return carePlan?['responsibilitySource'] == 'none';
    }).length;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        _StatChip(label: '대기 일정', value: '${schedules.length}개'),
        _StatChip(label: '지연', value: '$overdueCount개'),
        _StatChip(label: '중요 알림', value: '$pushCandidateCount개'),
        _StatChip(label: '담당 미정', value: '$missingAssigneeCount개'),
      ],
    );
  }
}

/// 카드 내부에서 상태값을 작게 강조하는 재사용 배지입니다.
class _InlineStatusBadge extends StatelessWidget {
  const _InlineStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  /// Inline Status Badge 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// 민감 기록 저장 여부를 설명과 함께 전환하는 공통 스위치입니다.
class _SensitiveSwitch extends StatelessWidget {
  const _SensitiveSwitch({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  /// Sensitive Switch 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      key: const ValueKey('record-sensitive-switch'),
      contentPadding: EdgeInsets.zero,
      value: value,
      onChanged: onChanged,
      title: const Text('민감 기록'),
      subtitle: const Text('viewer 권한 가족에게는 숨깁니다.'),
    );
  }
}

/// 기록 탭에서 섹션 제목, 비어 있음 문구, 기록 카드 목록을 묶습니다.
class _RecordsSection extends StatelessWidget {
  const _RecordsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  /// Records Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// 수정과 삭제 메뉴를 가진 단일 기록 카드입니다.
class _MenuRecordCard extends StatelessWidget {
  const _MenuRecordCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.color,
    required this.canEdit,
    required this.menuKey,
    required this.onEdit,
    required this.onDelete,
    this.collaboration,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool canEdit;
  final Key menuKey;
  final Future<void> Function() onEdit;
  final Future<void> Function() onDelete;
  final JsonMap? collaboration;

  /// Menu Record Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final isSensitive = collaboration?['isSensitive'] == true;
    final authorLabel = collaboration?['authorLabel'] as String?;
    final historyLabel = collaboration?['historyLabel'] as String?;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: _textMuted, height: 1.4),
                  ),
                ],
                if (collaboration != null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (authorLabel != null)
                        _InlineStatusBadge(
                          label: authorLabel,
                          color: _secondary,
                        ),
                      if (historyLabel != null)
                        _InlineStatusBadge(
                          label: historyLabel,
                          color: _textMuted,
                        ),
                      if (isSensitive)
                        const _InlineStatusBadge(label: '민감', color: _danger),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (canEdit)
            PopupMenuButton<String>(
              key: menuKey,
              onSelected: (value) async {
                if (value == 'edit') {
                  await onEdit();
                  return;
                }
                await onDelete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('수정')),
                PopupMenuItem(value: 'delete', child: Text('삭제')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(Icons.more_vert_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

/// 리포트와 대시보드에서 공통으로 쓰는 얇은 테두리 섹션 카드입니다.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  /// Section Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _surfaceBorder),
      ),
      child: child,
    );
  }
}

/// 아이콘과 라벨을 함께 표시하는 작은 액션 버튼입니다.
class _ActionPill extends StatelessWidget {
  const _ActionPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color color;
  final Future<void> Function() onTap;

  /// Action Pill 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w700, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// 대시보드의 짧은 상태 수치를 칩 형태로 보여줍니다.
class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  /// Stat Chip 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: _textMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

/// 비용 예측 상세 목록에서 한 행을 표현하는 화면용 값 객체입니다.
class _ForecastBreakdownEntry {
  const _ForecastBreakdownEntry({required this.label, required this.value});

  final String label;
  final String value;
}

/// 비용 예측의 카테고리별 금액 근거를 리스트로 표시합니다.
class _ForecastBreakdownList extends StatelessWidget {
  const _ForecastBreakdownList({required this.entries});

  final List<_ForecastBreakdownEntry> entries;

  /// Forecast Breakdown List 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          for (var index = 0; index < entries.length; index++) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    entries[index].label,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  entries[index].value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (index != entries.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

/// 예측 엔진이 만든 주요 인사이트 목록을 렌더링합니다.
class _ForecastInsightList extends StatelessWidget {
  const _ForecastInsightList({required this.insights});

  final List<JsonMap> insights;

  /// Forecast Insight List 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < insights.length; index++) ...[
          _ForecastInsightTile(insight: insights[index]),
          if (index != insights.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// 인사이트 하나의 심각도, 제목, 설명, 권장 액션을 표시합니다.
class _ForecastInsightTile extends StatelessWidget {
  const _ForecastInsightTile({required this.insight});

  final JsonMap insight;

  /// Forecast Insight Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final kind = insight['kind'] as String?;
    final color = _forecastInsightColor(kind);
    final monthlyImpact = _asNum(insight['monthlyImpact']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: Icon(_forecastInsightIcon(kind), color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        insight['title'] as String? ?? '예측 인사이트',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (monthlyImpact != null && monthlyImpact > 0) ...[
                      const SizedBox(width: 8),
                      Text(
                        _won(monthlyImpact),
                        style: TextStyle(
                          color: color,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  insight['body'] as String? ?? '',
                  style: const TextStyle(
                    color: _textMuted,
                    height: 1.45,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 병원 방문 전 확인할 최근 변화, 질문, 누락 기록 요약을 보여줍니다.
class _VisitReportSummaryCard extends StatelessWidget {
  const _VisitReportSummaryCard({
    required this.report,
    required this.summary,
    required this.share,
  });

  final JsonMap report;
  final JsonMap? summary;
  final JsonMap? share;

  /// Visit Report Summary Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    if (summary == null) {
      return Text(
        report['renderedText'] as String? ?? '',
        style: const TextStyle(height: 1.6),
      );
    }

    final recent30 = summary['recent30Days'] as JsonMap?;
    final weightTrend = recent30?['weightTrend'] as JsonMap?;
    final changes = _jsonMapList(recent30?['changes']);
    final questions = _jsonMapList(summary['questionList']);
    final missingRecords = _jsonMapList(summary['missingRecords']);
    final medications = _jsonMapList(summary['activeMedications']);
    final conditions = _jsonMapList(summary['conditions']);
    final visits = _jsonMapList(summary['recentVisits']);
    final share = this.share ?? (summary['share'] as JsonMap?);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _StatChip(
              label: '30일 증상',
              value: '${_asInt(recent30?['symptomCount']) ?? 0}건',
            ),
            _StatChip(
              label: '30일 방문',
              value: '${_asInt(recent30?['visitCount']) ?? 0}회',
            ),
            _StatChip(label: '체중 변화', value: _weightTrendLabel(weightTrend)),
            _StatChip(
              label: '공유 준비',
              value: share?['pdfStatus'] == 'ready' ? 'PDF 가능' : '텍스트',
            ),
          ],
        ),
        const SizedBox(height: 18),
        _ReportListSection(
          title: '최근 30일 변화',
          items: changes,
          titleKey: 'title',
          bodyKey: 'detail',
          emptyText: '최근 30일 변화 기록이 없습니다.',
        ),
        const SizedBox(height: 16),
        _ReportListSection(
          title: '수의사에게 물어볼 질문',
          items: questions,
          titleKey: 'question',
          bodyKey: 'reason',
          trailingKey: 'priority',
          emptyText: '제안 질문이 없습니다.',
        ),
        const SizedBox(height: 16),
        _ReportListSection(
          title: '주의해야 할 누락 기록',
          items: missingRecords,
          titleKey: 'title',
          bodyKey: 'reason',
          trailingKey: 'severity',
          emptyText: '큰 누락 기록이 없습니다.',
        ),
        if (medications.isNotEmpty || conditions.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReportCompactSection(
            title: '복약·질환',
            lines: [
              ...medications
                  .take(4)
                  .map((item) => item['label'] as String? ?? '복약 기록'),
              ...conditions
                  .take(4)
                  .map((item) => item['name'] as String? ?? '질환 기록'),
            ],
          ),
        ],
        if (visits.isNotEmpty) ...[
          const SizedBox(height: 16),
          _ReportCompactSection(
            title: '최근 방문',
            lines: visits
                .take(4)
                .map((item) => item['label'] as String? ?? '방문 기록')
                .toList(),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          report['notice'] as String? ??
              summary['notice'] as String? ??
              '진료 판단은 수의사와 상담해 주세요.',
          style: const TextStyle(color: _textMuted, height: 1.45, fontSize: 12),
        ),
      ],
    );
  }
}

/// 리포트 탭에서 제목과 항목 리스트를 공통 형식으로 표시합니다.
class _ReportListSection extends StatelessWidget {
  const _ReportListSection({
    required this.title,
    required this.items,
    required this.titleKey,
    required this.bodyKey,
    required this.emptyText,
    this.trailingKey,
  });

  final String title;
  final List<JsonMap> items;
  final String titleKey;
  final String bodyKey;
  final String emptyText;
  final String? trailingKey;

  /// Report List Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Text(emptyText, style: const TextStyle(color: _textMuted))
        else
          for (var index = 0; index < items.length; index++) ...[
            _ReportListTile(
              title: items[index][titleKey] as String? ?? title,
              body: items[index][bodyKey] as String? ?? '',
              trailing: trailingKey == null
                  ? null
                  : items[index][trailingKey] as String?,
            ),
            if (index != items.length - 1) const SizedBox(height: 8),
          ],
      ],
    );
  }
}

/// 리포트 목록 안의 단일 항목을 아이콘과 보조 문구로 표현합니다.
class _ReportListTile extends StatelessWidget {
  const _ReportListTile({
    required this.title,
    required this.body,
    this.trailing,
  });

  final String title;
  final String body;
  final String? trailing;

  /// Report List Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final color = _reportSeverityColor(trailing);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        _reportSeverityLabel(trailing),
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
                if (body.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: const TextStyle(
                      color: _textMuted,
                      height: 1.4,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 짧은 리포트 항목을 빽빽하게 나열할 때 쓰는 압축 섹션입니다.
class _ReportCompactSection extends StatelessWidget {
  const _ReportCompactSection({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  /// Report Compact Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        ...lines.map(
          (line) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('• $line', style: const TextStyle(height: 1.45)),
          ),
        ),
      ],
    );
  }
}

/// 예측 신뢰도, 나이 단계, 주요 비용 동인을 설명하는 카드입니다.
class _ForecastExplanationCard extends StatelessWidget {
  const _ForecastExplanationCard({
    required this.explanation,
    required this.forecast,
  });

  final JsonMap explanation;
  final JsonMap? forecast;

  /// Forecast Explanation Card 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final breedProfile = _jsonMapOrNull(explanation['breedProfile']);
    final drivers = _jsonMapList(explanation['drivers']);
    final plainSummary = _plainForecastSummary(
      forecast: forecast,
      breedProfile: breedProfile,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '왜 이렇게 계산됐나요',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          '입력한 프로필과 기록을 기준으로 매달 준비하면 좋을 비용을 나눠 계산했어요.',
          style: TextStyle(fontSize: 15, color: _textMuted, height: 1.5),
        ),
        if (breedProfile != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _InfoPill(
                label:
                    '${breedProfile['displayName'] as String? ?? '견종'} · ${breedProfile['sizeLabel'] as String? ?? ''}',
              ),
              _InfoPill(
                label: _forecastMatchTypeLabel(
                  breedProfile['matchType'] as String?,
                ),
              ),
            ],
          ),
        ],
        if (plainSummary.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            '추정 근거',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          ...plainSummary.map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '• $item',
                style: const TextStyle(height: 1.55, color: _textMuted),
              ),
            ),
          ),
        ],
        if (drivers.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            '비용을 키운 항목',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          ...drivers
              .take(5)
              .map((driver) => _ForecastDriverTile(driver: driver)),
        ],
      ],
    );
  }
}

/// 예측 동인 하나의 금액 영향과 근거 문장을 보여줍니다.
class _ForecastDriverTile extends StatelessWidget {
  const _ForecastDriverTile({required this.driver});

  final JsonMap driver;

  /// Forecast Driver Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _plainForecastDriverLabel(
                    driver['label'] as String? ?? '비용 요인',
                  ),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                _won(driver['monthlyImpact']),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _plainForecastDriverReason(driver),
            style: const TextStyle(color: _textMuted, height: 1.45),
          ),
        ],
      ),
    );
  }
}

/// 짧은 설명이나 상태값을 강조하는 공통 알약형 라벨입니다.
class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.label});

  final String label;

  /// Info Pill 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _surfaceSoft,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// 데이터가 없을 때 섹션 높이를 유지하며 빈 상태 문구를 표시합니다.
class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.text);

  final String text;

  /// Empty Line 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: const TextStyle(color: _textMuted)),
    );
  }
}

/// 날짜 값과 선택 액션을 동일한 형태로 제공하는 입력 타일입니다.
class _DateTile extends StatelessWidget {
  const _DateTile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  /// Date Tile 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: Row(
          children: [
            Expanded(child: Text(value.isEmpty ? '날짜 선택' : value)),
            const Icon(Icons.calendar_month_outlined, color: _textMuted),
          ],
        ),
      ),
    );
  }
}

/// 전체 화면 에디터의 앱바, 본문, 저장 버튼 배치를 통일합니다.
class _EditorScaffold extends StatelessWidget {
  const _EditorScaffold({required this.title, required this.child});

  final String title;
  final Widget child;

  /// Editor Scaffold 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        backgroundColor: _bg,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
              sliver: SliverToBoxAdapter(child: _SectionCard(child: child)),
            ),
          ],
        ),
      ),
    );
  }
}

/// 바텀시트 에디터의 제목, 본문, 액션 영역을 공통으로 구성합니다.
class _EditorSheet extends StatelessWidget {
  const _EditorSheet({required this.title, required this.child});

  final String title;
  final Widget child;

  /// Editor Sheet 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

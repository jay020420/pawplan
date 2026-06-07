part of '../../main.dart';

/// 건강 로그, 지출, 병원 방문 기록을 한곳에서 조회하고 편집하는 탭입니다.
class _RecordsTab extends StatelessWidget {
  const _RecordsTab({
    required this.healthLogs,
    required this.expenses,
    required this.visits,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onEditHealth,
    required this.onDeleteHealth,
    required this.onEditExpense,
    required this.onDeleteExpense,
    required this.onEditVisit,
    required this.onDeleteVisit,
    this.expenseStats,
  });

  final List<JsonMap> healthLogs;
  final List<JsonMap> expenses;
  final List<JsonMap> visits;
  final JsonMap? expenseStats;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function(JsonMap item) onEditHealth;
  final Future<void> Function(int id) onDeleteHealth;
  final Future<void> Function(JsonMap item) onEditExpense;
  final Future<void> Function(int id) onDeleteExpense;
  final Future<void> Function(JsonMap item) onEditVisit;
  final Future<void> Function(int id) onDeleteVisit;

  /// Records Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _RecordsSection(
                title: '건강 로그',
                children: healthLogs.isEmpty
                    ? const [_EmptyLine('건강 로그가 아직 없습니다.')]
                    : healthLogs
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['title'] as String? ?? '건강 기록',
                              subtitle: [
                                if ((item['memo'] as String?)?.isNotEmpty ??
                                    false)
                                  item['memo'] as String,
                                _formatDate(item['recordedAt'] as String?),
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.favorite_rounded,
                              color: _health,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'health-log-menu-${item['id']}',
                              ),
                              onEdit: () => onEditHealth(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteHealth(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '지출',
                children: [
                  if (expenseStats != null) ...[
                    _ExpenseStatsSection(stats: expenseStats!),
                    const SizedBox(height: 12),
                  ],
                  if (expenses.isEmpty)
                    const _EmptyLine('지출 기록이 아직 없습니다.')
                  else
                    ...expenses.map(
                      (item) => _MenuRecordCard(
                        title: item['vendorName'] as String? ?? '지출',
                        subtitle:
                            '${_won(item['amount'])} · ${_formatDate(item['expenseDate'] as String?)}',
                        icon: Icons.payments_outlined,
                        color: _expense,
                        collaboration: item['collaboration'] as JsonMap?,
                        canEdit: canEditRecords,
                        menuKey: ValueKey('expense-menu-${item['id']}'),
                        onEdit: () => onEditExpense(item),
                        onDelete: () {
                          final id = _asInt(item['id']);
                          if (id != null) return onDeleteExpense(id);
                          return Future<void>.value();
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '병원 방문',
                children: visits.isEmpty
                    ? const [_EmptyLine('병원 방문 기록이 아직 없습니다.')]
                    : visits
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['hospitalName'] as String? ?? '병원 기록',
                              subtitle: [
                                item['symptoms'] as String? ?? '',
                                _formatDate(item['visitDate'] as String?),
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.local_hospital_outlined,
                              color: _hospital,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'medical-visit-menu-${item['id']}',
                              ),
                              onEdit: () => onEditVisit(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteVisit(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
            ]),
          ),
        ),
      ],
    );
  }
}

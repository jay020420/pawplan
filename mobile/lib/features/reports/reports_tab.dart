part of '../../main.dart';

/// 비용 예측과 병원 방문 리포트를 한 화면에서 보여주는 리포트 탭입니다.
class _ReportsTab extends StatelessWidget {
  const _ReportsTab({
    required this.forecast,
    required this.latestReport,
    required this.visitReports,
    required this.onRefresh,
    required this.onRecalculate,
    required this.onGenerate,
  });

  final JsonMap? forecast;
  final JsonMap? latestReport;
  final List<JsonMap> visitReports;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onRecalculate;
  final Future<void> Function() onGenerate;

  /// Reports Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final basic = forecast?['basic'] as JsonMap?;
    final explanation = basic?['explanation'] as JsonMap?;
    final insights = _jsonMapList(explanation?['insights']);
    final reportSummary = latestReport?['summary'] as JsonMap?;
    final reportShare = latestReport?['share'] as JsonMap?;
    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '비용 예측',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('forecast-recalculate-button'),
                          onPressed: onRecalculate,
                          icon: const Icon(Icons.calculate_outlined),
                          label: const Text('재계산'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _StatChip(
                          label: '월 예측',
                          value: _won(basic?['monthlyEstimate']),
                        ),
                        _StatChip(
                          label: '6개월',
                          value: _won(basic?['sixMonthEstimate']),
                        ),
                        _StatChip(
                          label: '1년 예측',
                          value: _won(basic?['yearlyEstimate']),
                        ),
                      ],
                    ),
                    if (basic != null) ...[
                      const SizedBox(height: 16),
                      _ForecastBreakdownList(
                        entries: [
                          _ForecastBreakdownEntry(
                            label: '고정비',
                            value: _won(
                              (basic['breakdown'] as JsonMap?)?['fixedCost'],
                            ),
                          ),
                          _ForecastBreakdownEntry(
                            label: '예방관리비',
                            value: _won(
                              (basic['breakdown']
                                  as JsonMap?)?['plannedCareCost'],
                            ),
                          ),
                          _ForecastBreakdownEntry(
                            label: '돌발진료 예비비',
                            value: _won(
                              (basic['breakdown']
                                  as JsonMap?)?['riskAdjustedCost'],
                            ),
                          ),
                        ],
                      ),
                      if (insights.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        const Text(
                          '핵심 인사이트',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ForecastInsightList(insights: insights),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _SectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '방문 리포트',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        FilledButton.tonal(
                          key: const ValueKey('report-generate-button'),
                          onPressed: onGenerate,
                          child: const Text('새 리포트 생성'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (latestReport == null)
                      const Text(
                        '아직 생성된 리포트가 없습니다.',
                        style: TextStyle(color: _textMuted),
                      )
                    else ...[
                      Text(
                        latestReport?['title'] as String? ?? '최근 리포트',
                        key: const ValueKey('report-open-detail'),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _VisitReportSummaryCard(
                        report: latestReport!,
                        summary: reportSummary,
                        share: reportShare,
                      ),
                    ],
                    if (visitReports.isNotEmpty) ...[
                      const Divider(height: 28),
                      const Text(
                        '이전 리포트',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...visitReports
                          .take(5)
                          .map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                item['title'] as String? ?? '리포트',
                                style: const TextStyle(color: _textMuted),
                              ),
                            ),
                          ),
                    ],
                  ],
                ),
              ),
              if (explanation != null) ...[
                const SizedBox(height: 16),
                _SectionCard(
                  child: _ForecastExplanationCard(
                    explanation: explanation,
                    forecast: basic,
                  ),
                ),
              ],
            ]),
          ),
        ),
      ],
    );
  }
}

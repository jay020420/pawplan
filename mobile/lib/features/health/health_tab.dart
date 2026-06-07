part of '../../main.dart';

/// 체중 그래프, 배변 기록, 질환과 복약 현황을 보여주는 건강 탭입니다.
class _HealthTab extends StatelessWidget {
  const _HealthTab({
    required this.conditions,
    required this.medications,
    required this.healthLogs,
    required this.canEditRecords,
    required this.onRefresh,
    required this.onCreateCondition,
    required this.onEditCondition,
    required this.onDeleteCondition,
    required this.onCreateMedication,
    required this.onEditMedication,
    required this.onDeleteMedication,
    required this.onCreateBowelLog,
    required this.onDeleteBowelLog,
    this.targetWeightKg,
  });

  final List<JsonMap> conditions;
  final List<JsonMap> medications;
  final List<JsonMap> healthLogs;
  final num? targetWeightKg;
  final bool canEditRecords;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onCreateCondition;
  final Future<void> Function(JsonMap item) onEditCondition;
  final Future<void> Function(int id) onDeleteCondition;
  final Future<void> Function() onCreateMedication;
  final Future<void> Function(JsonMap item) onEditMedication;
  final Future<void> Function(int id) onDeleteMedication;
  final Future<void> Function(String bowelType) onCreateBowelLog;
  final Future<void> Function(int id) onDeleteBowelLog;

  /// 배변 상태 빠른 입력 바텀시트를 열어 선택 즉시 건강 로그를 생성합니다.
  void _openBowelSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BowelTypeSheet(
        onSelect: (type) {
          Navigator.of(ctx).pop();
          onCreateBowelLog(type);
        },
      ),
    );
  }

  /// Health Tab 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final bowelLogs =
        healthLogs.where((log) => log['logType'] == 'bowel').toList()
          ..sort(_compareByEventDateDesc);

    return _ScrollableTab(
      onRefresh: onRefresh,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              _SectionCard(
                child: canEditRecords
                    ? Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _ActionPill(
                            key: const ValueKey('condition-create-open'),
                            label: '질환 추가',
                            icon: Icons.add_chart_rounded,
                            color: _primarySoft,
                            onTap: onCreateCondition,
                          ),
                          _ActionPill(
                            key: const ValueKey('medication-create-open'),
                            label: '복약 추가',
                            icon: Icons.medication_outlined,
                            color: _health,
                            onTap: onCreateMedication,
                          ),
                          _ActionPill(
                            key: const ValueKey('bowel-create-open'),
                            label: '배변 기록',
                            icon: Icons.water_drop_outlined,
                            color: _secondary,
                            onTap: () async => _openBowelSheet(context),
                          ),
                        ],
                      )
                    : const _EmptyLine(
                        '보기 권한으로 참여 중입니다. 건강 정보 수정은 owner/editor만 가능합니다.',
                      ),
              ),
              const SizedBox(height: 16),
              _WeightGraph(
                healthLogs: healthLogs,
                targetWeightKg: targetWeightKg,
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '배변 기록',
                children: bowelLogs.isEmpty
                    ? const [_EmptyLine('배변 기록이 아직 없습니다.')]
                    : bowelLogs.map((item) {
                        final meta = item['metadata'] as JsonMap?;
                        final bowelType = meta?['bowelType'] as String?;
                        final isBlood = bowelType == 'blood';
                        final typeLabel = _bowelTypeLabels[bowelType] ?? '미확인';
                        final color = _bowelTypeColor(bowelType);
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isBlood
                                ? _danger.withValues(alpha: 0.06)
                                : _surfaceSoft,
                            borderRadius: BorderRadius.circular(18),
                            border: isBlood
                                ? Border.all(
                                    color: _danger.withValues(alpha: 0.3),
                                  )
                                : null,
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: color.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  typeLabel,
                                  style: TextStyle(
                                    color: color,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _formatDate(item['recordedAt'] as String?),
                                  style: const TextStyle(color: _textMuted),
                                ),
                              ),
                              if (isBlood)
                                const Padding(
                                  padding: EdgeInsets.only(right: 6),
                                  child: Icon(
                                    Icons.warning_amber_rounded,
                                    color: _danger,
                                    size: 18,
                                  ),
                                ),
                              if (canEditRecords)
                                GestureDetector(
                                  onTap: () {
                                    final id = _asInt(item['id']);
                                    if (id != null) onDeleteBowelLog(id);
                                  },
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: _textMuted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      }).toList(),
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '질환 관리',
                children: conditions.isEmpty
                    ? const [_EmptyLine('등록된 질환 정보가 없습니다.')]
                    : conditions
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['conditionName'] as String? ?? '질환',
                              subtitle: [
                                _conditionTypeLabel(
                                  item['conditionType'] as String?,
                                ),
                                item['notes'] as String? ?? '',
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.favorite_outline_rounded,
                              color: _primarySoft,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey('condition-menu-${item['id']}'),
                              onEdit: () => onEditCondition(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteCondition(id);
                                return Future<void>.value();
                              },
                            ),
                          )
                          .toList(),
              ),
              const SizedBox(height: 16),
              _RecordsSection(
                title: '복약 관리',
                children: medications.isEmpty
                    ? const [_EmptyLine('등록된 복약 정보가 없습니다.')]
                    : medications
                          .map(
                            (item) => _MenuRecordCard(
                              title: item['medicationName'] as String? ?? '복약',
                              subtitle: [
                                item['dosage'] as String? ?? '',
                                item['frequencyText'] as String? ?? '',
                              ].where((value) => value.isNotEmpty).join(' · '),
                              icon: Icons.medication_outlined,
                              color: _secondary,
                              collaboration: item['collaboration'] as JsonMap?,
                              canEdit: canEditRecords,
                              menuKey: ValueKey(
                                'medication-menu-${item['id']}',
                              ),
                              onEdit: () => onEditMedication(item),
                              onDelete: () {
                                final id = _asInt(item['id']);
                                if (id != null) return onDeleteMedication(id);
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

// ── 체중 그래프 ──────────────────────────────────────────────────────────────

class _WeightGraph extends StatefulWidget {
  const _WeightGraph({required this.healthLogs, this.targetWeightKg});

  final List<JsonMap> healthLogs;
  final num? targetWeightKg;

  @override
  State<_WeightGraph> createState() => _WeightGraphState();
}

/// 체중 그래프의 조회 기간 필터와 표시할 포인트를 계산합니다.
class _WeightGraphState extends State<_WeightGraph> {
  int _rangeDays = 30;

  /// 선택된 기간 안에 들어오는 체중 포인트만 날짜순으로 정렬합니다.
  List<MapEntry<DateTime, double>> _filteredPoints() {
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: _rangeDays));
    return widget.healthLogs
        .where((log) {
          if (log['logType'] != 'weight') return false;
          final date = DateTime.tryParse(log['recordedAt'] as String? ?? '');
          return date != null && !date.isBefore(cutoff);
        })
        .map((log) {
          final date = DateTime.parse(log['recordedAt'] as String);
          final value = _asNum(log['valueNumeric'])?.toDouble() ?? 0.0;
          return MapEntry(date, value);
        })
        .toList()
      ..sort((a, b) => a.key.compareTo(b.key));
  }

  /// Weight Graph State 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final points = _filteredPoints();
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '체중 변화',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final entry in [(30, '30일'), (90, '3개월'), (180, '6개월')])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entry.$2),
                    selected: _rangeDays == entry.$1,
                    onSelected: (_) => setState(() => _rangeDays = entry.$1),
                    visualDensity: VisualDensity.compact,
                    selectedColor: _health.withValues(alpha: 0.2),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      color: _rangeDays == entry.$1 ? _health : _textMuted,
                      fontWeight: _rangeDays == entry.$1
                          ? FontWeight.w700
                          : FontWeight.normal,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (points.isEmpty)
            const _EmptyLine('체중 기록이 없습니다. 건강 로그에서 weight 타입으로 추가해주세요.')
          else
            SizedBox(
              height: 160,
              child: CustomPaint(
                painter: _WeightChartPainter(
                  points: points,
                  targetKg: widget.targetWeightKg?.toDouble(),
                ),
                size: const Size(double.infinity, 160),
              ),
            ),
          if (widget.targetWeightKg != null) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  width: 20,
                  height: 1.5,
                  color: _expense.withValues(alpha: 0.7),
                ),
                const SizedBox(width: 6),
                Text(
                  '목표 ${widget.targetWeightKg!.toStringAsFixed(1)}kg',
                  style: const TextStyle(fontSize: 11, color: _textMuted),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 체중 포인트와 선형 그래프를 Canvas에 직접 렌더링합니다.
class _WeightChartPainter extends CustomPainter {
  const _WeightChartPainter({required this.points, this.targetKg});

  final List<MapEntry<DateTime, double>> points;
  final double? targetKg;

  static const _leftPad = 40.0;
  static const _rightPad = 8.0;
  static const _topPad = 12.0;
  static const _bottomPad = 20.0;

  /// 차트나 커스텀 그래픽을 캔버스 좌표계에 맞춰 직접 그립니다.
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final chartW = size.width - _leftPad - _rightPad;
    final chartH = size.height - _topPad - _bottomPad;

    final values = points.map((e) => e.value).toList();
    if (targetKg != null) values.add(targetKg!);
    final minVal = values.reduce((a, b) => a < b ? a : b);
    final maxVal = values.reduce((a, b) => a > b ? a : b);
    final range = (maxVal - minVal).clamp(0.5, double.infinity);
    final yMin = minVal - range * 0.15;
    final yMax = maxVal + range * 0.15;
    final yRange = yMax - yMin;

    final startMs = points.first.key.millisecondsSinceEpoch.toDouble();
    final endMs = points.last.key.millisecondsSinceEpoch.toDouble();
    final xRange = (endMs - startMs).clamp(1.0, double.infinity);

    /// 날짜 값을 그래프의 가로 좌표로 환산합니다.
    double toX(DateTime d) {
      if (points.length == 1) return _leftPad + chartW / 2;
      return _leftPad + (d.millisecondsSinceEpoch - startMs) / xRange * chartW;
    }

    /// 체중 값을 그래프의 세로 좌표로 환산합니다.
    double toY(double val) {
      return _topPad + chartH - (val - yMin) / yRange * chartH;
    }

    final gridPaint = Paint()
      ..color = const Color(0xFFE7CEC3).withValues(alpha: 0.5)
      ..strokeWidth = 0.5;
    for (int i = 0; i <= 3; i++) {
      final y = _topPad + chartH / 3 * i;
      canvas.drawLine(
        Offset(_leftPad, y),
        Offset(_leftPad + chartW, y),
        gridPaint,
      );
    }

    if (targetKg != null) {
      final ty = toY(targetKg!);
      final dashPaint = Paint()
        ..color = const Color(0xFFE3B65C).withValues(alpha: 0.8)
        ..strokeWidth = 1.5;
      double x = _leftPad;
      while (x < _leftPad + chartW) {
        final x2 = (x + 5).clamp(0.0, _leftPad + chartW);
        canvas.drawLine(Offset(x, ty), Offset(x2, ty), dashPaint);
        x += 9;
      }
    }

    final linePaint = Paint()
      ..color = const Color(0xFF7BA7CC)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final x = toX(points[i].key);
      final y = toY(points[i].value);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, linePaint);

    final dotFill = Paint()
      ..color = const Color(0xFF7BA7CC)
      ..style = PaintingStyle.fill;
    final dotBorder = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.fill;
    for (final p in points) {
      final x = toX(p.key);
      final y = toY(p.value);
      canvas.drawCircle(Offset(x, y), 4.0, dotBorder);
      canvas.drawCircle(Offset(x, y), 2.5, dotFill);
    }

    final tp = TextPainter(textDirection: ui.TextDirection.ltr);
    for (int i = 0; i <= 3; i++) {
      final val = yMax - (yRange / 3) * i;
      tp.text = TextSpan(
        text: val.toStringAsFixed(1),
        style: const TextStyle(color: Color(0xFF6D5D57), fontSize: 9),
      );
      tp.layout();
      tp.paint(canvas, Offset(0, _topPad + chartH / 3 * i - 5));
    }
  }

  /// 차트 입력 데이터가 바뀌었을 때만 다시 그리도록 이전 painter와 비교합니다.
  @override
  bool shouldRepaint(_WeightChartPainter old) =>
      old.points != points || old.targetKg != targetKg;
}

// ── 지출 통계 섹션 ───────────────────────────────────────────────────────────

class _ExpenseStatsSection extends StatelessWidget {
  const _ExpenseStatsSection({required this.stats});

  final JsonMap stats;

  /// Expense Stats Section 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final today = _asNum(stats['today']) ?? 0;
    final thisWeek = _asNum(stats['thisWeek']) ?? 0;
    final thisMonth = _asNum(stats['thisMonth']) ?? 0;
    final byCategory = _jsonMapList(stats['byCategory']);
    final monthlyTotals = _jsonMapList(stats['monthlyTotals']);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _expense.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '지출 통계',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ExpenseStatCell(label: '오늘', value: _won(today)),
              ),
              Expanded(
                child: _ExpenseStatCell(label: '이번주', value: _won(thisWeek)),
              ),
              Expanded(
                child: _ExpenseStatCell(label: '이번달', value: _won(thisMonth)),
              ),
            ],
          ),
          if (byCategory.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '카테고리별 (이번달)',
              style: TextStyle(fontSize: 11, color: _textMuted),
            ),
            const SizedBox(height: 6),
            ...byCategory.take(5).map((cat) {
              final catKey = cat['category'] as String? ?? '';
              final label = _expenseCategoryLabels[catKey] ?? catKey;
              final ratio = (_asNum(cat['ratio']) ?? 0.0).toDouble().clamp(
                0.0,
                1.0,
              );
              final amount = _asNum(cat['amount']) ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Row(
                  children: [
                    SizedBox(
                      width: 56,
                      child: Text(
                        label,
                        style: const TextStyle(fontSize: 11),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: ratio,
                          backgroundColor: const Color(
                            0xFFE7CEC3,
                          ).withValues(alpha: 0.5),
                          color: _expense,
                          minHeight: 6,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _won(amount),
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
          if (monthlyTotals.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              '최근 3개월',
              style: TextStyle(fontSize: 11, color: _textMuted),
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 84,
              child: _MonthlyBarChart(months: monthlyTotals),
            ),
          ],
        ],
      ),
    );
  }
}

/// 지출 통계 카드 안에서 하나의 금액 지표를 표시합니다.
class _ExpenseStatCell extends StatelessWidget {
  const _ExpenseStatCell({required this.label, required this.value});

  final String label;
  final String value;

  /// Expense Stat Cell 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: _textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// 월별 지출 금액을 비교 가능한 막대 차트로 표현합니다.
class _MonthlyBarChart extends StatelessWidget {
  const _MonthlyBarChart({required this.months});

  final List<JsonMap> months;

  /// Monthly Bar Chart 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    final amounts = months
        .map((m) => _asNum(m['amount'])?.toDouble() ?? 0.0)
        .toList();
    final maxAmt = amounts.fold(0.0, (a, b) => a > b ? a : b);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (int i = 0; i < months.length; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    _won(amounts[i]),
                    style: const TextStyle(fontSize: 9, color: _textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 3),
                  Container(
                    height: maxAmt > 0
                        ? (amounts[i] / maxAmt * 40).clamp(3.0, 40.0)
                        : 3.0,
                    decoration: BoxDecoration(
                      color: _expense.withValues(
                        alpha:
                            0.5 + 0.5 * i / (months.length - 1).clamp(1, 999),
                      ),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${months[i]['month']}월',
                    style: const TextStyle(fontSize: 10, color: _textMuted),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ── 배변 타입 선택 바텀시트 ──────────────────────────────────────────────────

class _BowelTypeSheet extends StatelessWidget {
  const _BowelTypeSheet({required this.onSelect});

  final void Function(String type) onSelect;

  /// Bowel Type Sheet 위젯의 화면 배치와 사용자 상호작용 콜백을 구성합니다.
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '배변 상태 선택',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            ...(_bowelTypeLabels.entries.map((entry) {
              final color = _bowelTypeColor(entry.key);
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => onSelect(entry.key),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Text(
                        entry.value,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: color,
                          fontSize: 16,
                        ),
                      ),
                      if (entry.key == 'blood') ...[
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: _danger,
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          '수의사 상담 권장',
                          style: TextStyle(fontSize: 12, color: _danger),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            })),
          ],
        ),
      ),
    );
  }
}

// ── ReportsTab ───────────────────────────────────────────────────────────────

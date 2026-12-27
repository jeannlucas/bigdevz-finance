import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import 'summary.dart';

/// Linha do saldo previsto dia a dia, para o cartão escuro do saldo.
/// Passar o mouse ou arrastar o dedo mostra o valor de cada dia.
class BalanceProjectionChart extends StatefulWidget {
  const BalanceProjectionChart({
    super.key,
    required this.current,
    required this.points,
    required this.obscure,
  });

  final Money current;
  final List<ProjectionPoint> points;
  final bool obscure;

  /// Dia de menor saldo na janela; o primeiro, em caso de empate.
  static ProjectionPoint lowest(List<ProjectionPoint> points) => points.reduce(
    (low, point) => point.balance.cents < low.balance.cents ? point : low,
  );

  @override
  State<BalanceProjectionChart> createState() => _BalanceProjectionChartState();
}

class _BalanceProjectionChartState extends State<BalanceProjectionChart> {
  static const _height = 140.0;
  static const _lineColors = [Color(0xFF38BDF8), Color(0xFF34D399)];
  static const _lowColor = Color(0xFFFBBF24);
  static const _dotBorder = Color(0xFF172554);
  static const _tooltipWidth = 150.0;

  int? _active;

  void _activate(double dx, double width) {
    final last = widget.points.length - 1;
    final index = (dx / width * last).round().clamp(0, last);
    if (index != _active) setState(() => _active = index);
  }

  void _clear() => setState(() => _active = null);

  /// Um ponto por dia; a curva só suaviza o caminho entre eles.
  Widget _chart(List<ProjectionPoint> points, int lowest) {
    final values = [for (final point in points) point.balance.cents];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    // Folga para a linha e os pontos não encostarem nas bordas.
    final gap = math.max(1, high - low) * 0.18;
    final active = _active;
    final drops = values[lowest] < widget.current.cents;

    FlDotPainter dot(Color color) => FlDotCirclePainter(
      radius: 5,
      color: color,
      strokeWidth: 3,
      strokeColor: _dotBorder,
    );

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: (points.length - 1).toDouble(),
        minY: low - gap,
        maxY: high + gap,
        lineTouchData: const LineTouchData(enabled: false),
        titlesData: const FlTitlesData(show: false),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: (high - low + gap * 2) / 4,
          getDrawingHorizontalLine: (_) => const FlLine(
            color: Colors.white12,
            strokeWidth: 1,
            dashArray: [4, 6],
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            // Linha do zero, só quando o saldo a cruza.
            if (low < 0 && high > 0)
              HorizontalLine(
                y: 0,
                color: _lowColor.withValues(alpha: 0.7),
                strokeWidth: 1,
              ),
          ],
          verticalLines: [
            if (active != null)
              VerticalLine(
                x: active.toDouble(),
                color: Colors.white54,
                strokeWidth: 1,
              ),
          ],
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final (index, cents) in values.indexed)
                FlSpot(index.toDouble(), cents.toDouble()),
            ],
            isCurved: true,
            curveSmoothness: 0.3,
            preventCurveOverShooting: true,
            isStrokeCapRound: true,
            barWidth: 3,
            gradient: const LinearGradient(colors: _lineColors),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  _lineColors.last.withValues(alpha: 0.35),
                  _lineColors.last.withValues(alpha: 0),
                ],
              ),
            ),
            dotData: FlDotData(
              checkToShowDot: (spot, _) =>
                  spot.x == active || (drops && spot.x == lowest),
              getDotPainter: (spot, _, _, _) =>
                  dot(drops && spot.x == lowest ? _lowColor : Colors.white),
            ),
          ),
        ],
      ),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
    );
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final lowest = BalanceProjectionChart.lowest(points);
    final last = points.last;
    const labelStyle = TextStyle(color: Colors.white70, fontSize: 11);

    return Semantics(
      label: widget.obscure
          ? 'Gráfico do saldo previsto para os próximos 30 dias. Valores ocultos.'
          : 'Gráfico do saldo previsto. Hoje ${widget.current.brl}, '
                'menor saldo ${lowest.balance.brl} em ${formatDayMonth(lowest.date)}, '
                '${last.balance.brl} em ${formatDayMonth(last.date)}.',
      excludeSemantics: true,
      child: Column(
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final active = _active;
              return MouseRegion(
                onHover: (event) => _activate(event.localPosition.dx, width),
                onExit: (_) => _clear(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) =>
                      _activate(details.localPosition.dx, width),
                  onHorizontalDragUpdate: (details) =>
                      _activate(details.localPosition.dx, width),
                  onHorizontalDragEnd: (_) => _clear(),
                  child: SizedBox(
                    height: _height,
                    width: width,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: _chart(points, points.indexOf(lowest)),
                        ),
                        if (active != null)
                          Positioned(
                            top: 0,
                            left: (width * active / (points.length - 1) + 10)
                                .clamp(0, math.max(0, width - _tooltipWidth)),
                            width: _tooltipWidth,
                            child: IgnorePointer(
                              child: _Tooltip(
                                point: points[active],
                                obscure: widget.obscure,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Text('Hoje', style: labelStyle),
              const Spacer(),
              Text(formatDayMonth(last.date), style: labelStyle),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tooltip extends StatelessWidget {
  const _Tooltip({required this.point, required this.obscure});

  final ProjectionPoint point;
  final bool obscure;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            obscure ? r'R$ ••••••••' : point.balance.brl,
            style: const TextStyle(
              color: Color(0xFF14243B),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            'no fim de ${formatDayMonth(point.date)}',
            style: const TextStyle(color: Color(0xFF5A6E85), fontSize: 11),
          ),
        ],
      ),
    ),
  );
}

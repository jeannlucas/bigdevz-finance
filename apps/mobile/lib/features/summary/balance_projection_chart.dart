import 'dart:math' as math;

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
  static const _height = 96.0;
  static const _tooltipWidth = 150.0;

  int? _active;

  void _activate(double dx, double width) {
    final last = widget.points.length - 1;
    final index = (dx / width * last).round().clamp(0, last);
    if (index != _active) setState(() => _active = index);
  }

  void _clear() => setState(() => _active = null);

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
                          child: CustomPaint(
                            painter: _ProjectionPainter(
                              current: widget.current.cents,
                              values: [for (final p in points) p.balance.cents],
                              lowest: points.indexOf(lowest),
                              active: active,
                            ),
                          ),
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

class _ProjectionPainter extends CustomPainter {
  const _ProjectionPainter({
    required this.current,
    required this.values,
    required this.lowest,
    required this.active,
  });

  final int current;
  final List<int> values;
  final int lowest;
  final int? active;

  static const _lowColor = Color(0xFFFBBF24);

  @override
  void paint(Canvas canvas, Size size) {
    var low = math.min(current, values.reduce(math.min));
    var high = math.max(current, values.reduce(math.max));
    if (low == high) {
      low -= 1;
      high += 1;
    }
    const inset = 8.0;
    double x(int index) => size.width * index / (values.length - 1);
    double y(int cents) =>
        inset + (size.height - inset * 2) * (high - cents) / (high - low);

    // Degraus: o saldo só muda no dia do vencimento.
    final line = Path()..moveTo(0, y(current));
    for (var i = 0; i < values.length; i++) {
      line
        ..lineTo(x(i), y(i == 0 ? current : values[i - 1]))
        ..lineTo(x(i), y(values[i]));
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas
      // Some antes da base: o eixo não começa no zero.
      ..drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.18),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(Offset.zero & size),
      )
      ..drawPath(
        line,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );

    // Linha do zero, só quando o saldo a cruza.
    if (low < 0 && high > 0) {
      canvas.drawLine(
        Offset(0, y(0)),
        Offset(size.width, y(0)),
        Paint()
          ..color = _lowColor.withValues(alpha: 0.7)
          ..strokeWidth = 1,
      );
    }

    final hovered = active;
    if (hovered != null) {
      canvas.drawLine(
        Offset(x(hovered), 0),
        Offset(x(hovered), size.height),
        Paint()
          ..color = Colors.white54
          ..strokeWidth = 1,
      );
    }
    void dot(int index, Color color) => canvas
      ..drawCircle(
        Offset(x(index), y(values[index])),
        6,
        Paint()..color = const Color(0xFF172554),
      )
      ..drawCircle(
        Offset(x(index), y(values[index])),
        4,
        Paint()..color = color,
      );
    if (values[lowest] < current) dot(lowest, _lowColor);
    if (hovered != null) dot(hovered, Colors.white);
  }

  @override
  bool shouldRepaint(covariant _ProjectionPainter old) =>
      old.active != active || old.current != current || old.values != values;
}

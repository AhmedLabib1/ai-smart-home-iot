import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';

class TemperatureGauge extends StatelessWidget {
  const TemperatureGauge({
    super.key,
    required this.temperature,
    this.simulated = true,
  });
  final double temperature;
  final bool simulated;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final min = math.min(18.0, (temperature - 2).floorToDouble());
    final max = math.max(36.0, (temperature + 2).ceilToDouble());
    return Semantics(
      image: true,
      label:
          '${simulated ? 'Simulated room' : 'Room'} temperature ${temperature.toStringAsFixed(1)} degrees Celsius',
      child: ExcludeSemantics(
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 228),
            child: AspectRatio(
              aspectRatio: 1.23,
              child: CustomPaint(
                painter: _GaugePainter(
                  (temperature - min) / (max - min),
                  AppTheme.brass(context),
                  theme.colorScheme.outlineVariant,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: FractionallySizedBox(
                        heightFactor: .52,
                        widthFactor: .66,
                        alignment: const Alignment(0, .26),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'ROOM TEMPERATURE',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                              Text(
                                '${temperature.toStringAsFixed(1)}°',
                                style: theme.textTheme.displaySmall?.copyWith(
                                  fontSize: 44,
                                ),
                              ),
                              Text(
                                simulated ? 'Celsius · simulated' : 'Celsius',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 30,
                      bottom: 8,
                      child: Text(
                        '${min.toInt()}°',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Positioned(
                      right: 30,
                      bottom: 8,
                      child: Text(
                        '${max.toInt()}°',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  const _GaugePainter(this.fraction, this.accent, this.track);
  final double fraction;
  final Color accent;
  final Color track;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * .55);
    final radius = size.height * .39;
    const start = math.pi * .76;
    const sweep = math.pi * 1.48;
    final arc = Rect.fromCircle(center: center, radius: radius);
    final brush = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arc, start, sweep, false, brush..color = track);
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: math.pi * 2,
      colors: [
        accent,
        Color.lerp(accent, const Color(0xFFA76B32), .36)!,
        accent,
      ],
      transform: const GradientRotation(start),
    ).createShader(arc);
    canvas.drawArc(arc, start, sweep * fraction, false, brush..shader = shader);
    final ticks = Paint()
      ..color = track
      ..strokeWidth = 1.2;
    for (int i = 0; i <= 36; i++) {
      final angle = start + sweep * i / 36;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(
        center + direction * (radius + 9),
        center + direction * (radius + (i % 6 == 0 ? 16 : 12)),
        ticks,
      );
    }
    final angle = start + sweep * fraction;
    final pointer = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(pointer, 5.9, Paint()..color = const Color(0xFFFFF8ED));
    canvas.drawCircle(pointer, 4.1, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction || old.accent != accent || old.track != track;
}

class ClimateHistory extends StatefulWidget {
  const ClimateHistory({super.key});
  @override
  State<ClimateHistory> createState() => _ClimateHistoryState();
}

class _ClimateHistoryState extends State<ClimateHistory> {
  int _hours = 24;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final end = state.clock();
    final start = end.subtract(Duration(hours: _hours));
    final samples = _samples(state, start, end);
    return Scaffold(
      appBar: pageBar(context, 'Climate history', subtitle: 'Smart climate'),
      body: AtriumPage(
        children: [
          Intro(
            'Climate trends',
            state.usesFirebase
                ? 'Readings collected during this session.'
                : 'Simulated historical readings.',
            kicker: 'ROOM INSIGHTS',
          ),
          SegmentRow(
            options: const {
              6: '6 hours',
              24: '24 hours',
              168: '7 days',
              720: '30 days',
            },
            selected: _hours,
            onChanged: (hours) => setState(() => _hours = hours),
          ),
          const SizedBox(height: 9),
          if (samples.length < 2)
            const FeedbackPanel(
              icon: Icons.show_chart_rounded,
              title: 'Waiting for more samples',
            )
          else ...[
            _Chart(
              'Temperature',
              '°C',
              samples,
              start,
              end,
              (sample) => sample.temperature,
            ),
            const SizedBox(height: 9),
            _Chart(
              'Humidity',
              '%',
              samples,
              start,
              end,
              (sample) => sample.humidity,
            ),
          ],
          const SizedBox(height: 9),
          FeedbackPanel(
            icon: Icons.info_outline,
            title: state.usesFirebase ? 'Session history' : 'Demo data',
            detail: state.usesFirebase
                ? 'Atrium records a point at most once per minute while connected.'
                : 'Readings are simulated, not measurements.',
          ),
        ],
      ),
    );
  }
}

List<ClimateSample> _samples(
  HomeController state,
  DateTime start,
  DateTime end,
) => state.home.history
    .where(
      (sample) => !sample.time.isBefore(start) && !sample.time.isAfter(end),
    )
    .toList();

class ClimateSparkline extends StatelessWidget {
  const ClimateSparkline({super.key});
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final end = state.clock();
    final start = end.subtract(const Duration(hours: 24));
    final samples = _samples(state, start, end);
    if (samples.length < 2) {
      return const FeedbackPanel(
        icon: Icons.show_chart,
        title: 'Waiting for more samples',
      );
    }
    return _Chart(
      'Temperature',
      '°C',
      samples,
      start,
      end,
      (sample) => sample.temperature,
      compact: true,
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart(
    this.title,
    this.unit,
    this.samples,
    this.start,
    this.end,
    this.extract, {
    this.compact = false,
  });
  final String title;
  final String unit;
  final List<ClimateSample> samples;
  final DateTime start;
  final DateTime end;
  final double Function(ClimateSample) extract;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = samples.map(extract).toList();
    final smallest = values.reduce(math.min);
    final largest = values.reduce(math.max);
    final low = smallest.floorToDouble();
    final high = math.max(low + 1, largest.ceilToDouble());
    final duration = end.difference(start).inMilliseconds;
    final stride = math.max(1, (samples.length / 220).ceil());
    Offset point(int i) => Offset(
      samples[i].time.difference(start).inMilliseconds / duration,
      (values[i] - low) / (high - low),
    );
    final points = [
      for (var i = 0; i < samples.length - 1; i += stride) point(i),
      point(samples.length - 1),
    ];
    final material = MaterialLocalizations.of(context);
    String timeLabel(DateTime time) => end.difference(start).inHours > 24
        ? material.formatCompactDate(time.toLocal())
        : material.formatTimeOfDay(TimeOfDay.fromDateTime(time.toLocal()));
    final labels = [
      timeLabel(start),
      timeLabel(start.add(Duration(milliseconds: duration ~/ 2))),
      'Now',
    ];
    final chartHeight = compact ? 63.0 : 91.0;
    return SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact) ...[
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                StatusPill(unit),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${values.last.toStringAsFixed(1)}$unit',
              style: theme.textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
          ],
          Semantics(
            label:
                '$title history. Range ${smallest.toStringAsFixed(1)} to ${largest.toStringAsFixed(1)}$unit.',
            child: Row(
              children: [
                SizedBox(
                  height: chartHeight,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${high.toInt()}$unit',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 9),
                      ),
                      Text(
                        '${low.toInt()}$unit',
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 9),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: chartHeight,
                    child: CustomPaint(
                      painter: _ChartPainter(
                        points,
                        theme.colorScheme.primary,
                        theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 5),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 5,
              children: [
                for (final label in labels)
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 10),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            TwoUp(
              _Extremum('Minimum', '${smallest.toStringAsFixed(1)}$unit'),
              _Extremum('Maximum', '${largest.toStringAsFixed(1)}$unit'),
            ),
          ],
        ],
      ),
    );
  }
}

class _Extremum extends StatelessWidget {
  const _Extremum(this.label, this.value);
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.bodySmall),
      Text(value, style: Theme.of(context).textTheme.titleMedium),
    ],
  );
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter(this.points, this.color, this.grid);
  final List<Offset> points;
  final Color color;
  final Color grid;
  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height - 8;
    final width = size.width - 4;
    final guides = Paint()..color = grid;
    for (final fraction in [0.0, .33, .66, 1.0]) {
      final y = 4 + height * fraction;
      for (double x = 0; x < width; x += 5) {
        canvas.drawLine(Offset(x, y), Offset(x + 2, y), guides);
      }
    }
    final line = Path();
    for (final (i, point) in points.indexed) {
      final x = point.dx * width;
      final y = 4 + (1 - point.dy) * height;
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    final area = Path.from(line)
      ..lineTo(points.last.dx * width, height + 4)
      ..lineTo(points.first.dx * width, height + 4)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .23), color.withValues(alpha: .015)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 1.7
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      Offset(points.last.dx * width, 4 + (1 - points.last.dy) * height),
      2.3,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.points != points || old.color != color || old.grid != grid;
}

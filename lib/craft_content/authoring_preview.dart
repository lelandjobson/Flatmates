import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../paper_crafting/catalog.dart';
import '../paper_crafting/preview.dart';
import 'definition.dart';
import 'generated.dart';
import 'geometry.dart';
import 'packing.dart';

/// Developer-only inspection. This never places parts or changes content.
class ContentAuthoringPreview extends StatefulWidget {
  const ContentAuthoringPreview({super.key});
  @override
  State<ContentAuthoringPreview> createState() =>
      _ContentAuthoringPreviewState();
}

class _ContentAuthoringPreviewState extends State<ContentAuthoringPreview> {
  late ContentDefinition selected = contentRegistry.versions.first;
  int mode = 0;
  double progress = 0;
  Map<String, dynamic>? report;
  @override
  void initState() {
    super.initState();
    loadReport();
  }

  Future<void> loadReport() async {
    final key = selected.ref.key;
    Map<String, dynamic>? value;
    try {
      value = jsonDecode(
        await rootBundle.loadString(
          'assets/craft_content/reports/${selected.id}-v${selected.revision}.json',
          cache: false,
        ),
      );
    } on FlutterError {
      value = null;
    }
    if (mounted && selected.ref.key == key) setState(() => report = value);
  }

  @override
  Widget build(BuildContext context) {
    final definition = craftDefinition(selected.id, selected.revision);
    final net = definition.net;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: DropdownButton<String>(
            isExpanded: true,
            value: selected.ref.key,
            items: [
              for (final d in contentRegistry.versions)
                DropdownMenuItem(
                  value: d.ref.key,
                  child: Text(
                    '${d.metadata['label']} · v${d.revision}${d.metadata['published'] == false ? ' ◇' : ''}',
                  ),
                ),
            ],
            onChanged: (key) {
              if (key == null) return;
              setState(() {
                selected = contentRegistry.versions.firstWhere(
                  (d) => d.ref.key == key,
                );
                report = null;
                progress = 0;
              });
              loadReport();
            },
          ),
        ),
        Wrap(
          spacing: 4,
          children: [
            for (final (i, label) in ['Flat', 'Fold', '3D', 'Packing'].indexed)
              ChoiceChip(
                label: Text(label),
                selected: mode == i,
                onSelected: (_) => setState(() => mode = i),
              ),
          ],
        ),
        if (net != null && mode < 2)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              '${net.outline.bounds.width.toStringAsFixed(0)} × ${net.outline.bounds.height.toStringAsFixed(0)} · ${net.outline.area.toStringAsFixed(0)} u² · ${net.hinges.length} folds',
            ),
          ),
        Expanded(
          child: switch (mode) {
            0 =>
              net == null
                  ? const SizedBox.shrink()
                  : CustomPaint(
                      painter: _NetPainter(net),
                      child: const SizedBox.expand(),
                    ),
            1 =>
              net == null
                  ? const SizedBox.shrink()
                  : PatternFoldPreview(
                      key: ValueKey(selected.ref.key),
                      definition: definition,
                      color: 'white',
                      progress: progress,
                      onDone: () {},
                    ),
            2 => CraftPreview(
              key: ValueKey(selected.ref.key),
              kind: selected.id,
              contentRevision: selected.revision,
              orbit: true,
            ),
            _ =>
              report == null
                  ? const Center(child: Text('—'))
                  : _PackingReport(report: report!),
          },
        ),
        if (mode == 1 && net != null)
          Slider(
            value: progress,
            onChanged: (v) => setState(() => progress = v),
          ),
      ],
    );
  }
}

Path _path(Polygon2 p) {
  final result = Path()..fillType = PathFillType.evenOdd;
  for (final ring in p.rings) {
    result.addPolygon([for (final v in ring) Offset(v.dx, v.dy)], true);
  }
  return result;
}

class _NetPainter extends CustomPainter {
  _NetPainter(this.net);
  final NetDefinition net;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = net.outline.bounds;
    final scale = math.min(
      (size.width - 32) / math.max(100, bounds.width),
      (size.height - 32) / math.max(100, bounds.height),
    );
    if (scale <= 0) return;
    canvas.translate(
      (size.width - 100 * scale) / 2,
      (size.height - 100 * scale) / 2,
    );
    canvas.scale(scale);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 100, 100),
      Paint()..color = Colors.white12,
    );
    for (var x = 0.0; x <= 100; x += 5) {
      for (var y = 0.0; y <= 100; y += 5) {
        canvas.drawCircle(Offset(x, y), .3, Paint()..color = Colors.white30);
      }
    }
    canvas.drawPath(
      _path(net.outline),
      Paint()..color = const Color(0xffe8dfc6).withValues(alpha: .5),
    );
    canvas.drawPath(
      _path(net.outline),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 / scale,
    );
    for (final h in net.hinges) {
      canvas.drawLine(
        Offset(h.a.dx, h.a.dy),
        Offset(h.b.dx, h.b.dy),
        Paint()
          ..color = Colors.amber
          ..strokeWidth = 1 / scale,
      );
    }
  }

  @override
  bool shouldRepaint(_NetPainter old) => old.net != net;
}

class _PackingReport extends StatelessWidget {
  const _PackingReport({required this.report});
  final Map<String, dynamic> report;
  @override
  Widget build(BuildContext context) {
    final metrics = report['metrics'], baseline = report['baseline']['metrics'];
    final placements = report['placements'] as List;
    final job = PackingJob.fromJson(report['job'], contentRegistry);
    final analyzer = PackingAnalyzer(contentRegistry);
    final sheets = placements.map((p) => p['sheet'] as int).toSet().toList()
      ..sort();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            Text('${metrics['sheets'] ?? '—'} sheets'),
            Text(
              '${((metrics['utilization'] ?? 0) * 100).toStringAsFixed(1)}%',
            ),
            Text('Baseline ${baseline?['sheets'] ?? '—'}'),
            Text('${(metrics['cutLength'] ?? 0).toStringAsFixed(1)} cut'),
          ],
        ),
        for (final entry in (report['outcomes'] as Map).entries)
          Text(
            '${entry.key} · ${_status(entry.value['status'])}',
            softWrap: true,
          ),
        for (final sheet in sheets)
          AspectRatio(
            aspectRatio: job.paper.width / job.paper.height,
            child: CustomPaint(
              painter: _PackingPainter(job, analyzer, [
                for (final p in placements.where((p) => p['sheet'] == sheet))
                  Map<String, dynamic>.from(p),
              ]),
            ),
          ),
      ],
    );
  }
}

class _PackingPainter extends CustomPainter {
  _PackingPainter(this.job, this.analyzer, this.placements);
  final PackingJob job;
  final PackingAnalyzer analyzer;
  final List<Map<String, dynamic>> placements;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(8, 8);
    canvas.scale(
      (size.width - 16) / job.paper.width,
      (size.height - 16) / job.paper.height,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, 0, job.paper.width, job.paper.height),
      Paint()..color = Colors.white12,
    );
    for (final (i, p) in placements.indexed) {
      final piece = job.pieces.firstWhere((v) => v.id == p['id']);
      final polygon = analyzer.placed(piece.ref, p);
      canvas.drawPath(
        _path(polygon),
        Paint()
          ..color = Colors.primaries[i % Colors.primaries.length].withValues(
            alpha: .55,
          ),
      );
      canvas.drawPath(
        _path(polygon),
        Paint()
          ..color = Colors.white70
          ..style = PaintingStyle.stroke
          ..strokeWidth = .35,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PackingPainter old) => old.placements != placements;
}

String _status(String value) => switch (value) {
  'proven_minimum_grid' => 'Minimum · grid',
  'feasible_unresolved' => 'Feasible · unresolved',
  'feasible_outside_search_limit' => 'Feasible · limit reached',
  'infeasible_grid' => 'No grid fit',
  _ => 'Unresolved',
};

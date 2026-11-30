import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:fluffychat/utils/device_hub/device_hub_client.dart';
import 'package:fluffychat/widgets/qing_style.dart';
import 'package:flutter/material.dart';

/// Qing · 用量统计
///
/// 数据来自 X2 上 hermes 各个 state.db 的 session_model_usage：
/// 请求数、输入输出、缓存与推理 token，按模型、provider、人设、时间桶聚合。
/// 成本估算偏差较大，页面不展示金额，只看用量与次数。
class UsagePage extends StatefulWidget {
  const UsagePage({super.key});

  @override
  State<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends State<UsagePage> {
  static const _ranges = <String, String>{
    'today': '今日',
    '7d': '7 天',
    '30d': '30 天',
  };

  /// 图表色板：明暗主题下都能分辨
  static const _palette = <Color>[
    Color(0xFF4C7DF0),
    Color(0xFF57A773),
    Color(0xFFC4873B),
    Color(0xFF9A6FD0),
    Color(0xFFD06A6A),
    Color(0xFF3FA9A0),
    Color(0xFF8A8F98),
  ];

  String _range = 'today';
  String _persona = 'all';
  bool _includeAux = true;
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _personas = const [];

  @override
  void initState() {
    super.initState();
    _loadPersonas();
    _load();
  }

  Future<void> _loadPersonas() async {
    try {
      final rows = await DeviceHubClient.personas();
      if (!mounted) return;
      setState(() => _personas = rows
          .where((p) => '${p['id'] ?? ''}'.isNotEmpty)
          .toList(growable: false));
    } catch (_) {
      // 拉不到人设列表就只保留「全部」，不影响用量本身
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await DeviceHubClient.usage(
        range: _range,
        persona: _persona,
        includeAux: _includeAux,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  // ---------------- 小工具 ----------------

  double _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? 0;
    return 0;
  }

  List<Map<String, dynamic>> _asMaps(dynamic v) => ((v as List?) ?? const [])
      .whereType<Map>()
      .map((e) => e.cast<String, dynamic>())
      .toList();

  String _tokens(double n) {
    if (n >= 1000000000) return '${(n / 1000000000).toStringAsFixed(2)}B';
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
    return n.toStringAsFixed(0);
  }

  String _personaLabel(String id) {
    if (id == 'all') return '全部人设';
    for (final p in _personas) {
      if ('${p['id']}' == id) return '${p['label'] ?? id}';
    }
    return id;
  }

  double _bucketTokens(Map<String, dynamic> b) =>
      _num(b['input_tokens']) + _num(b['output_tokens']);

  /// 今日按小时、其余按天：只保留首/中/尾三个刻度，避免挤在一起
  String? _axisLabel(String bucket, int index, int total) {
    if (total <= 1) return null;
    final picks = {0, total ~/ 2, total - 1};
    if (!picks.contains(index)) return null;
    if (bucket.length >= 13 && bucket.contains(':')) {
      final hh = bucket.substring(11, 13);
      return '${int.tryParse(hh) ?? hh}时';
    }
    final parts = bucket.split('-');
    if (parts.length == 3) {
      return '${int.tryParse(parts[1]) ?? parts[1]}/'
          '${int.tryParse(parts[2]) ?? parts[2]}';
    }
    return bucket;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: qingPageBackground(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: const Text('用量'),
        actions: [
          if (_personas.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: '按人设筛选',
              onSelected: (v) {
                if (v == _persona) return;
                setState(() => _persona = v);
                _load();
              },
              itemBuilder: (context) => [
                for (final p in <Map<String, dynamic>>[
                  {'id': 'all', 'label': '全部人设'},
                  ..._personas,
                ])
                  PopupMenuItem(
                    value: '${p['id']}',
                    child: Row(
                      children: [
                        Icon(
                          '${p['id']}' == _persona
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${p['label'] ?? p['id']}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.face_outlined, size: 18),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Text(
                        _personaLabel(_persona),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    const Icon(Icons.arrow_drop_down, size: 18),
                  ],
                ),
              ),
            ),
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: QingSegmented(
              values: _ranges.keys.toList(),
              labels: _ranges.values.toList(),
              selected: _range,
              onChanged: (v) {
                if (v == _range) return;
                setState(() => _range = v);
                _load();
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            QingCard(
                              child: Text(
                                '读取失败：$_error',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ],
                        )
                      : _buildBody(theme, _data ?? const {}),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme, Map<String, dynamic> data) {
    final totals =
        (data['totals'] as Map?)?.cast<String, dynamic>() ?? const {};
    final models = _asMaps(data['by_model']);
    final providers = _asMaps(data['by_provider']);
    final buckets = _asMaps(data['buckets']);

    final calls = _num(totals['calls']);
    final tin = _num(totals['input_tokens']);
    final tout = _num(totals['output_tokens']);
    final cache = _num(totals['cache_read_tokens']);
    final reason = _num(totals['reasoning_tokens']);
    final cacheRate = (tin + cache) > 0 ? (cache / (tin + cache) * 100) : 0.0;
    final reasonRate = tout > 0 ? (reason / tout * 100) : 0.0;

    final tokenSeries = [for (final b in buckets) _bucketTokens(b)];
    final callSeries = [for (final b in buckets) _num(b['calls'])];
    final resLabel = data['resolution'] == 'hour' ? '按小时' : '按天';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: [
        // ---------- 概览 ----------
        Row(
          children: [
            Expanded(child: _statCard(theme, '请求', '${calls.toInt()}', '次')),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                theme,
                'Tokens',
                _tokens(tin + tout),
                '入 ${_tokens(tin)} · 出 ${_tokens(tout)}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _statCard(
                theme,
                '缓存命中',
                '${cacheRate.toStringAsFixed(0)}%',
                '缓存读取 ${_tokens(cache)}',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _statCard(
                theme,
                '推理 Tokens',
                _tokens(reason),
                '占输出 ${reasonRate.toStringAsFixed(0)}%',
              ),
            ),
          ],
        ),

        // ---------- 用量趋势 ----------
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: QingSectionTitle('用量趋势')),
            Text(
              resLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        QingCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _chartTitle(theme, 'Tokens（输入 + 输出）'),
              const SizedBox(height: 4),
              _trendChart(
                theme,
                buckets: buckets,
                values: tokenSeries,
                tokenAxis: true,
              ),
              const SizedBox(height: 16),
              _chartTitle(theme, '请求次数'),
              const SizedBox(height: 4),
              _trendChart(
                theme,
                buckets: buckets,
                values: callSeries,
                tokenAxis: false,
                height: 130,
              ),
              const SizedBox(height: 4),
              Text(
                '只统计到当前时刻；数据来自本机 state.db，每 60 秒刷新。',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 10.5,
                  height: 1.5,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),

        // ---------- 供应商占比 ----------
        const SizedBox(height: 18),
        const QingSectionTitle('供应商占比'),
        QingCard(
          child: providers.isEmpty
              ? Text(
                  '这段时间还没有调用记录',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                )
              : _providerPie(theme, providers),
        ),

        // ---------- 明细 ----------
        const SizedBox(height: 18),
        Row(
          children: [
            const Expanded(child: QingSectionTitle('模型明细')),
            Text(
              '含后台任务',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            Switch(
              value: _includeAux,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (v) {
                setState(() => _includeAux = v);
                _load();
              },
            ),
          ],
        ),
        QingCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: models.isEmpty
              ? Text(
                  '暂无数据',
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                )
              : Column(
                  children: [
                    for (var i = 0; i < models.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 18,
                          thickness: 0.5,
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.6),
                        ),
                      _modelRow(theme, models[i], data),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 10),
        Text(
          '点任意一行查看该模型的用量与次数趋势。',
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 10.5,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  // ---------------- 组件 ----------------

  Widget _chartTitle(ThemeData theme, String text) {
    return Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }

  Widget _statCard(ThemeData theme, String label, String value, String sub) {
    return QingCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 10.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _trendChart(
    ThemeData theme, {
    required List<Map<String, dynamic>> buckets,
    required List<double> values,
    required bool tokenAxis,
    double height = 150,
  }) {
    if (values.isEmpty) {
      return SizedBox(
        height: height,
        child: Center(
          child: Text(
            '暂无数据',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }
    String axisValue(double v) =>
        tokenAxis || v >= 1000 ? _tokens(v) : v.toStringAsFixed(0);

    final maxV = values.reduce((a, b) => a > b ? a : b);
    final top = maxV <= 0 ? 1.0 : maxV * 1.15;
    final spots = <FlSpot>[
      for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i]),
    ];
    final line = theme.colorScheme.primary;

    return SizedBox(
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14, top: 8),
              child: LineChart(
                LineChartData(
                  minX: 0,
                  maxX: math.max(1.0, (values.length - 1).toDouble()),
                  minY: 0,
                  maxY: top,
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: top / 3,
                    getDrawingHorizontalLine: (v) => FlLine(
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.35),
                      strokeWidth: 0.6,
                    ),
                  ),
                  titlesData: const FlTitlesData(show: false),
                  borderData: FlBorderData(show: false),
                  lineTouchData: const LineTouchData(enabled: false),
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      curveSmoothness: 0.22,
                      color: line,
                      barWidth: 2.2,
                      dotData: FlDotData(
                        show: values.length <= 12,
                        getDotPainter: (spot, pct, bar, i) =>
                            FlDotCirclePainter(
                          radius: 2.4,
                          color: line,
                          strokeWidth: 0,
                        ),
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            line.withValues(alpha: 0.26),
                            line.withValues(alpha: 0.02),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 2,
            top: 0,
            child: Text(
              axisValue(maxV),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 9.5,
                color: theme.colorScheme.outline,
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < buckets.length; i++)
                  if (_axisLabel(
                          '${buckets[i]['bucket']}', i, buckets.length) !=
                      null)
                    Text(
                      _axisLabel(
                          '${buckets[i]['bucket']}', i, buckets.length)!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 9.5,
                        color: theme.colorScheme.outline,
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _providerPie(
    ThemeData theme,
    List<Map<String, dynamic>> providers,
  ) {
    final totalTokens = providers.fold<double>(
        0, (s, p) => s + _num(p['input_tokens']) + _num(p['output_tokens']));
    final byTokens = totalTokens > 0;
    final items = providers
        .map((p) {
          final prov = '${p['provider'] ?? 'custom'}';
          final host = '${p['host'] ?? ''}';
          final tokens = _num(p['input_tokens']) + _num(p['output_tokens']);
          return (
            label: host.isEmpty ? prov : '$prov · $host',
            value: byTokens ? tokens : _num(p['calls']),
          );
        })
        .where((e) => e.value > 0)
        .toList();
    if (items.isEmpty) {
      return Text(
        '暂无数据',
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      );
    }
    final sum = items.fold<double>(0, (s, e) => s + e.value);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: 118,
          height: 118,
          child: PieChart(
            PieChartData(
              centerSpaceRadius: 34,
              sectionsSpace: 2,
              startDegreeOffset: -90,
              sections: [
                for (var i = 0; i < items.length; i++)
                  PieChartSectionData(
                    value: items[i].value,
                    color: _palette[i % _palette.length],
                    title: '',
                    radius: 22,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _palette[i % _palette.length],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          items[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              theme.textTheme.bodySmall?.copyWith(fontSize: 11),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${(items[i].value / sum * 100).toStringAsFixed(0)}%',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              Text(
                byTokens ? '按 Tokens 用量占比' : '用量无数据，改按请求数占比',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 9.5,
                  color: theme.colorScheme.outline,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _modelRow(
    ThemeData theme,
    Map<String, dynamic> m,
    Map<String, dynamic> data,
  ) {
    final host = '${m['host'] ?? ''}';
    final provider = '${m['provider'] ?? 'custom'}';
    final cache = _num(m['cache_read_tokens']);
    final totalTokens = _num(m['input_tokens']) + _num(m['output_tokens']);

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _showModelTrend(m, data),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${m['model'] ?? '-'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _tokens(totalTokens),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    host.isEmpty ? provider : '$provider · $host',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 9.5,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${_num(m['calls']).toInt()} 次 · '
                    '入 ${_tokens(_num(m['input_tokens']))} · '
                    '出 ${_tokens(_num(m['output_tokens']))} · '
                    '缓存 ${_tokens(cache)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 10,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showModelTrend(Map<String, dynamic> m, Map<String, dynamic> data) {
    final model = '${m['model'] ?? '-'}';
    final provTxt = '${m['provider'] ?? 'custom'}';
    final hostTxt = '${m['host'] ?? ''}';
    final buckets = _asMaps(data['buckets']);
    final raw = (data['model_buckets'] as Map?) ?? const {};
    final series = _asMaps(raw[model]);
    final byBucket = <String, Map<String, dynamic>>{
      for (final s in series) '${s['bucket']}': s,
    };
    final tokenValues = [
      for (final b in buckets)
        _num((byBucket['${b['bucket']}'] ?? const {})['input_tokens']) +
            _num((byBucket['${b['bucket']}'] ?? const {})['output_tokens']),
    ];
    final callValues = [
      for (final b in buckets)
        _num((byBucket['${b['bucket']}'] ?? const {})['calls']),
    ];
    final totalTokens = _num(m['input_tokens']) + _num(m['output_tokens']);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                model,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                '$provTxt${hostTxt.isEmpty ? '' : ' · $hostTxt'} · '
                '${_range == 'today' ? '按小时' : '按天'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              _chartTitle(theme, 'Tokens（输入 + 输出）'),
              const SizedBox(height: 4),
              _trendChart(
                theme,
                buckets: buckets,
                values: tokenValues,
                tokenAxis: true,
                height: 140,
              ),
              const SizedBox(height: 14),
              _chartTitle(theme, '请求次数'),
              const SizedBox(height: 4),
              _trendChart(
                theme,
                buckets: buckets,
                values: callValues,
                tokenAxis: false,
                height: 110,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _statCard(
                      theme,
                      '该模型 Tokens',
                      _tokens(totalTokens),
                      '入 ${_tokens(_num(m['input_tokens']))} · '
                          '出 ${_tokens(_num(m['output_tokens']))}',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _statCard(
                      theme,
                      '请求次数',
                      '${_num(m['calls']).toInt()}',
                      '缓存 ${_tokens(_num(m['cache_read_tokens']))}',
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

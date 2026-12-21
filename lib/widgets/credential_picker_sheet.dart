import 'package:flutter/material.dart';

enum CredentialPickKind { selected, manual, newEnv }

/// 凭据选择结果。
/// - [name]：选中的已有凭据变量名（kind == selected 时非空）
/// - [manual]：展开「手动填写变量名」
/// - [newEnv]：进入「新建环境变量」流程
class CredentialPick {
  final CredentialPickKind kind;
  final String? name;

  const CredentialPick._(this.kind, {this.name});

  factory CredentialPick.selected(String name) =>
      CredentialPick._(CredentialPickKind.selected, name: name);
  static const CredentialPick manual =
      CredentialPick._(CredentialPickKind.manual);
  static const CredentialPick newEnv =
      CredentialPick._(CredentialPickKind.newEnv);
}

/// 共享凭据选择器底部面板。
///
/// 页面内只保留「当前值 + 更换」，所有凭据统一在本面板里按
/// 当前使用 / 常用（引用次数）/ 模型服务 / 基础设施 分组展示，
/// 支持跨分组搜索。绝不回显密钥值。
Future<CredentialPick?> showCredentialPicker({
  required BuildContext context,
  required List<Map<String, dynamic>> credentials,
  String? current,
  String title = '选择凭据',
}) {
  return showModalBottomSheet<CredentialPick>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _CredentialPickerSheet(
      credentials: credentials,
      current: current,
      title: title,
    ),
  );
}

class _CredentialPickerSheet extends StatefulWidget {
  const _CredentialPickerSheet({
    required this.credentials,
    required this.current,
    required this.title,
  });

  final List<Map<String, dynamic>> credentials;
  final String? current;
  final String title;

  @override
  State<_CredentialPickerSheet> createState() => _CredentialPickerSheetState();
}

class _CredentialPickerSheetState extends State<_CredentialPickerSheet> {
  final TextEditingController _search = TextEditingController();

  // 只把「像密钥」的变量放进选择器，避免 BASE_URL 之类混进来。
  static const _secretHints = ['KEY', 'TOKEN', 'SECRET', 'PAT', 'CODE', 'PASS'];
  // 基础设施类：这类不是模型供应商，单独归一组。
  static const _infraHints = [
    'CLOUDFLARE',
    'GITHUB',
    'MATRIX',
    'SMTP',
    'KAGGLE',
    'TUP_BLOG',
    'CIVITAI',
    'BOX',
    'DISCORD',
    'TELEGRAM',
  ];

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _secrets {
    return widget.credentials.where((e) {
      final n = '${e['name']}'.toUpperCase();
      return _secretHints.any((k) => n.contains(k));
    }).toList();
  }

  int _refs(Map<String, dynamic> e) {
    final r = e['references'];
    return r is List ? r.length : 0;
  }

  String _groupOf(String name) {
    final n = name.toUpperCase();
    if (_infraHints.any((k) => n.contains(k))) return '基础设施';
    return '模型服务';
  }

  Widget _row(Map<String, dynamic> e, ThemeData theme) {
    final name = '${e['name']}';
    final resolved = e['resolved'] == true;
    final shadowed = e['shadowed'] == true;
    final refs = _refs(e);
    final isCurrent = name == widget.current;

    late final Color dot;
    late final String tip;
    if (!resolved) {
      dot = theme.colorScheme.error;
      tip = '缺失';
    } else if (shadowed) {
      dot = Colors.amber;
      tip = '被用户级遮蔽';
    } else {
      dot = Colors.green;
      tip = '已解析';
    }

    return ListTile(
      dense: true,
      selected: isCurrent,
      leading: Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
      ),
      title: Text(
        name,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: isCurrent ? FontWeight.w600 : null,
        ),
      ),
      subtitle: Text(
        '$tip${refs > 0 ? ' · 被引用 $refs 处' : ''}',
        style: theme.textTheme.bodySmall,
      ),
      trailing: isCurrent
          ? Icon(Icons.check, size: 18, color: theme.colorScheme.primary)
          : null,
      onTap: () => Navigator.pop(context, CredentialPick.selected(name)),
    );
  }

  Widget _group(String title, List<Map<String, dynamic>> items, ThemeData theme) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 2),
          child: Text(
            '$title · ${items.length}',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
        ),
        for (final e in items) _row(e, theme),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secrets = _secrets;
    final q = _search.text.trim().toUpperCase();

    Widget list;
    if (q.isNotEmpty) {
      final matches = secrets
          .where((e) => '${e['name']}'.toUpperCase().contains(q))
          .toList();
      list = matches.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  '没有匹配的凭据',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          : _group('搜索结果', matches, theme);
    } else {
      final currentItems = secrets
          .where((e) => '${e['name']}' == widget.current)
          .toList();
      final frequent = secrets
          .where((e) => _refs(e) > 0 && '${e['name']}' != widget.current)
          .toList()
        ..sort((a, b) => _refs(b).compareTo(_refs(a)));
      final modelItems = secrets.where((e) {
        final n = '${e['name']}';
        return n != widget.current &&
            _refs(e) == 0 &&
            _groupOf(n) == '模型服务';
      }).toList();
      final infraItems = secrets.where((e) {
        final n = '${e['name']}';
        return n != widget.current &&
            _refs(e) == 0 &&
            _groupOf(n) == '基础设施';
      }).toList();

      list = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _group('当前使用', currentItems, theme),
          _group('常用（按引用次数）', frequent, theme),
          _group('模型服务', modelItems, theme),
          _group('基础设施', infraItems, theme),
        ],
      );
    }

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
              child: Column(
                children: [
                  Text(
                    widget.title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '搜索凭据（共 ${secrets.length} 个）',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: SingleChildScrollView(child: list)),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, CredentialPick.manual),
                      icon: const Icon(Icons.edit_outlined, size: 16),
                      label: const Text('手动填写'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, CredentialPick.newEnv),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('新建环境变量'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:fluffychat/utils/device_hub/device_hub_client.dart';
import 'package:fluffychat/widgets/credential_picker_sheet.dart';
import 'package:fluffychat/widgets/qing_style.dart';
import 'package:flutter/material.dart';

/// Qing · 编辑辅助模型
///
/// 对应 config.yaml 的 `auxiliary.<key>`：上下文压缩、图片理解等不直接参与聊天、
/// 但会消耗额度的后台任务。改完下一轮生效。
class AuxiliaryEditPage extends StatefulWidget {
  const AuxiliaryEditPage({
    super.key,
    required this.persona,
    required this.item,
    this.candidates = const [],
  });

  final String persona;
  final Map<String, dynamic> item;

  /// 当前人设的候选池，用于一键填充模型/端点/凭据
  final List<Map<String, dynamic>> candidates;

  @override
  State<AuxiliaryEditPage> createState() => _AuxiliaryEditPageState();
}

class _AuxiliaryEditPageState extends State<AuxiliaryEditPage> {
  late final TextEditingController _model =
      TextEditingController(text: '${widget.item['model'] ?? ''}');
  late final TextEditingController _baseUrl =
      TextEditingController(text: '${widget.item['base_url'] ?? ''}');
  late final TextEditingController _keyEnv =
      TextEditingController(text: '${widget.item['key_env'] ?? ''}');

  List<Map<String, dynamic>> _creds = const [];
  bool _saving = false;
  bool _fetching = false;
  bool _allScopes = false;

  @override
  void initState() {
    super.initState();
    _loadCreds();
  }

  @override
  void dispose() {
    _model.dispose();
    _baseUrl.dispose();
    _keyEnv.dispose();
    super.dispose();
  }

  Future<void> _loadCreds() async {
    try {
      final items = await DeviceHubClient.credentials(withRefs: true);
      if (!mounted) return;
      setState(() => _creds = items);
    } catch (_) {}
  }

  /// 打开共享凭据选择器，选中的变量名写回 key_env。
  Future<void> _pickCredential() async {
    final current = _keyEnv.text.trim();
    final pick = await showCredentialPicker(
      context: context,
      credentials: _creds,
      current: current.isEmpty ? null : current,
    );
    if (pick == null || !mounted) return;
    if (pick.kind == CredentialPickKind.selected) {
      setState(() => _keyEnv.text = pick.name ?? '');
    } else if (pick.kind == CredentialPickKind.newEnv) {
      await _createEnv();
    }
    // manual：已有的变量名输入框就在下方，直接让用户填
  }

  /// 新建环境变量：把值写入系统级 .env，成功后把变量名填进 key_env。
  Future<void> _createEnv() async {
    final theme = Theme.of(context);
    final nameCtrl = TextEditingController();
    final valueCtrl = TextEditingController();
    var obscure = true;
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('新建环境变量'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: '变量名（如 MY_API_KEY）',
                  helperText: '大写字母/数字/下划线，以 _KEY / _TOKEN 等结尾',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: valueCtrl,
                obscureText: obscure,
                maxLines: obscure ? 1 : 3,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                  labelText: '密钥值',
                  helperText: '只写系统级 .env，不回显',
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: Icon(obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined, size: 18),
                    onPressed: () => setLocal(() => obscure = !obscure),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '写入 /etc/hermes/.env（root:root 600，自动备份）。',
                style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.5,
                    color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
              onPressed: () {
                final n = nameCtrl.text.trim().toUpperCase();
                final v = valueCtrl.text.trim();
                if (n.isEmpty || v.isEmpty) {
                  _toast('变量名和值都不能为空');
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('保存')),
          ],
        ),
      ),
    );
    if (saved != true) {
      nameCtrl.dispose();
      valueCtrl.dispose();
      return;
    }
    final name = nameCtrl.text.trim().toUpperCase();
    final value = valueCtrl.text.trim();
    nameCtrl.dispose();
    valueCtrl.dispose();
    setState(() => _saving = true);
    try {
      await DeviceHubClient.setCredential(name: name, value: value);
      if (!mounted) return;
      setState(() => _keyEnv.text = name);
      _toast('已新建 $name');
    } catch (e) {
      if (!mounted) return;
      _toast('新建失败：$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickModel() async {
    final base = _baseUrl.text.trim();
    if (!base.startsWith('http')) {
      _toast('先把端点填好，再拉模型列表');
      return;
    }
    setState(() => _fetching = true);
    try {
      final data = await DeviceHubClient.endpointModels(
        baseUrl: base,
        keyEnv: _keyEnv.text.trim(),
      );
      final models =
          ((data['models'] as List?) ?? const []).map((e) => '$e').toList();
      if (!mounted) return;
      if (models.isEmpty) {
        _toast('该端点没有返回模型列表');
        return;
      }
      final picked = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.6,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
                  child: Row(
                    children: [
                      Text('选择模型（${models.length}）',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      const Spacer(),
                      Text(base,
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 10,
                              color: Theme.of(context).colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                const Divider(height: 0.5),
                Expanded(
                  child: ListView.builder(
                    itemCount: models.length,
                    itemBuilder: (context, i) => ListTile(
                      dense: true,
                      title: Text(models[i],
                          style: Theme.of(context).textTheme.bodySmall),
                      trailing: models[i] == _model.text
                          ? Icon(Icons.check,
                              size: 16,
                              color: Theme.of(context).colorScheme.primary)
                          : null,
                      onTap: () => Navigator.pop(context, models[i]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (picked != null && mounted) {
        setState(() => _model.text = picked);
      }
    } catch (e) {
      _toast('拉取失败：$e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _save() async {
    final model = _model.text.trim();
    final base = _baseUrl.text.trim();
    if (model.isEmpty || base.isEmpty) {
      _toast('模型与端点不能为空');
      return;
    }
    setState(() => _saving = true);
    try {
      await DeviceHubClient.saveAuxiliary(
        persona: widget.persona,
        key: '${widget.item['key']}',
        model: model,
        baseUrl: base,
        keyEnv: _keyEnv.text.trim(),
        scope: _allScopes ? 'all' : 'persona',
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('保存失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: qingPageBackground(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        title: Text('编辑${widget.item['label'] ?? widget.item['key']}'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          QingCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.candidates.isNotEmpty) ...[
                  Text('从候选池选择（点一下自动填模型、端点、凭据）',
                      style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final c in widget.candidates)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${c['label'] ?? c['key']}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () => setState(() {
                            _model.text = '${c['model'] ?? ''}';
                            _baseUrl.text = '${c['base_url'] ?? ''}';
                            _keyEnv.text = '${c['key_env'] ?? ''}';
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _model,
                  decoration: InputDecoration(
                    labelText: '模型 ID',
                    isDense: true,
                    suffixIcon: _fetching
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: '从端点拉取模型列表',
                            onPressed: _pickModel,
                            icon: const Icon(Icons.list_alt, size: 20),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _baseUrl,
                  decoration: const InputDecoration(
                    labelText: '端点（如 http://127.0.0.1:3010/v1）',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Text('凭据（环境变量）',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 6),
                // 共享凭据选择器：页面内只显示当前值 + 更换，不再平铺芯片
                InkWell(
                  onTap: _pickCredential,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: theme.colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.key_outlined,
                            size: 18, color: theme.colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('当前凭据',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant)),
                              const SizedBox(height: 2),
                              Text(
                                _keyEnv.text.trim().isEmpty
                                    ? '未选择'
                                    : _keyEnv.text.trim(),
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: _keyEnv.text.trim().isEmpty
                                      ? theme.colorScheme.onSurfaceVariant
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('更换',
                            style: theme.textTheme.labelLarge
                                ?.copyWith(color: theme.colorScheme.primary)),
                        const SizedBox(width: 2),
                        Icon(Icons.chevron_right,
                            size: 18, color: theme.colorScheme.primary),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _keyEnv,
                  decoration: const InputDecoration(
                    labelText: '环境变量名（可手动填写，如 GPTLOAD_API_KEY）',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          QingCard(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('同步到全部人设',
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text('开启后三个人设的${widget.item['label'] ?? widget.item['key']}都用这个模型',
                              style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: theme.colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    Switch(
                      value: _allScopes,
                      onChanged: (v) => setState(() => _allScopes = v),
                    ),
                  ],
                ),
                if (_allScopes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      '会覆盖另外两个人设当前的设置；凭据留空则各自保留原有的',
                      style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '上下文压缩用的模型只处理长对话摘要，换它不会影响聊天主模型。'
            '改完下一轮对话生效，不需要重启。',
            style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 11, height: 1.6, color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
            child: Text(_saving ? '保存中…' : '保存'),
          ),
        ],
      ),
    );
  }
}

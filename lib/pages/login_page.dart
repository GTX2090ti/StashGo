import 'package:flutter/material.dart';

import '../api/stash_api.dart';
import '../models/models.dart';
import '../settings/app_settings.dart';
import '../widgets/common.dart';
import '../widgets/zh_toolbar.dart';
import '../l10n/l10n.dart';

/// 登录页：档案管理（多档案 + 内网/外网双地址）+ 连接测试。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _nameCtrl = TextEditingController();
  final _lanCtrl = TextEditingController();
  final _wanCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();

  bool _testing = false;
  bool _saving = false;
  bool _obscure = true;
  String _status = '';
  bool _statusError = false;

  @override
  void initState() {
    super.initState();
    // 地址一变就重算明文传输告警
    _lanCtrl.addListener(_onAddrChanged);
    _wanCtrl.addListener(_onAddrChanged);
    final p = AppSettings.instance.currentProfile;
    if (p != null) {
      _nameCtrl.text = p.name;
      _lanCtrl.text = p.lanUrl;
      _wanCtrl.text = p.wanUrl;
      _keyCtrl.text = p.apiKey;
    } else {
      _nameCtrl.text = 'Stash';
    }
  }

  void _onAddrChanged() {
    if (mounted) setState(() {});
  }

  /// 任一地址为「明文 + 非局域网」时要提示 ApiKey 泄露风险。
  bool get _insecure =>
      isInsecureTransport(_lanCtrl.text) || isInsecureTransport(_wanCtrl.text);

  @override
  void dispose() {
    _lanCtrl.removeListener(_onAddrChanged);
    _wanCtrl.removeListener(_onAddrChanged);
    _nameCtrl.dispose();
    _lanCtrl.dispose();
    _wanCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Profile _collect() {
    final name = _nameCtrl.text.trim().isEmpty
        ? 'Stash'
        : _nameCtrl.text.trim();
    return Profile(
      name: name,
      lanUrl: normalizeBase(_lanCtrl.text.trim()),
      wanUrl: normalizeBase(_wanCtrl.text.trim()),
      apiKey: _keyCtrl.text.trim(),
    );
  }

  bool get _valid =>
      _lanCtrl.text.trim().isNotEmpty || _wanCtrl.text.trim().isNotEmpty;

  Future<void> _test() async {
    if (!_valid) {
      setState(() {
        _statusError = true;
        _status = tr('请至少填写一个地址');
      });
      return;
    }
    setState(() {
      _testing = true;
      _statusError = false;
      _status = tr('测试连接中…');
    });
    final p = _collect();
    final base = p.lanUrl.isNotEmpty ? p.lanUrl : p.wanUrl;
    try {
      final v = await StashApi(base, p.apiKey).version();
      if (!mounted) return;
      setState(() {
        _statusError = false;
        _status = tr('连接成功，Stash 版本 {v}', {'v': v});
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusError = true;
        _status = tr('连接失败：{error}', {'error': e});
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    if (!_valid) {
      setState(() {
        _statusError = true;
        _status = tr('请至少填写一个地址');
      });
      return;
    }
    setState(() => _saving = true);
    try {
      await AppSettings.instance.upsertProfile(_collect());
      if (!mounted) return;
      await AppSettings.instance.autoSelect(tr('保存档案'));
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/home', (r) => false);
    } catch (e) {
      // 任何异常都要复位按钮，否则「保存并进入」会永久禁用。
      if (mounted) {
        setState(() {
          _saving = false;
          _statusError = true;
          _status = '${tr('保存失败')}: $e';
        });
      } else {
        _saving = false;
      }
    } finally {
      if (mounted && _saving) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cfg = AppSettings.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Stash')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('连接到 Stash 服务器'), style: theme.textTheme.titleLarge),
                const SizedBox(height: 20),
                TextField(
                  controller: _nameCtrl,
                  contextMenuBuilder: zhContextMenuBuilder,
                  decoration:  InputDecoration(labelText: tr('档案名称')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _lanCtrl,
                  keyboardType: TextInputType.url,
                  contextMenuBuilder: zhContextMenuBuilder,
                  decoration:  InputDecoration(
                    labelText: tr('内网地址'),
                    hintText: 'http://192.168.1.100:9999',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _wanCtrl,
                  keyboardType: TextInputType.url,
                  contextMenuBuilder: zhContextMenuBuilder,
                  decoration:  InputDecoration(
                    labelText: tr('外网地址'),
                    hintText: 'http://stash.example.com:9999',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _keyCtrl,
                  obscureText: _obscure,
                  contextMenuBuilder: zhContextMenuBuilder,
                  decoration: InputDecoration(
                    labelText: 'ApiKey',
                    suffixIcon: IconButton(
                      icon: Icon(_obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('填写内外网双地址后，App 会实测延迟并自动选路。'),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (_insecure) ...[
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          size: 16, color: Color(0xFFE5A03D)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          tr('该地址不走 HTTPS 且不在局域网内：ApiKey 会以明文随请求发送，'
                              '可能被中间人截获。建议改用 https，或只在内网填该地址。'),
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: const Color(0xFFE5A03D)),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Row(children: [
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: _testing ? null : _test,
                      child: Text(_testing ? tr('测试中…') : tr('测试连接')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? tr('保存中…') : tr('保存并进入')),
                    ),
                  ),
                ]),
                if (_status.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    _status,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: _statusError
                            ? const Color(0xFFE5533D)
                            : const Color(0xFF35C77B)),
                  ),
                ],
                if (cfg.profiles.length > 1) ...[
                  const SizedBox(height: 28),
                  Text(tr('已有档案'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  for (final p in cfg.profiles)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        p.name == cfg.currentProfileName
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                          [p.lanUrl, p.wanUrl].where((e) => e.isNotEmpty).join('  ·  ')),
                      onTap: () async {
                        await cfg.switchTo(p.name);
                        if (!mounted) return;
                        setState(() {
                          _nameCtrl.text = p.name;
                          _lanCtrl.text = p.lanUrl;
                          _wanCtrl.text = p.wanUrl;
                          _keyCtrl.text = p.apiKey;
                        });
                      },
                      trailing: cfg.profiles.length <= 1
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => cfg.removeProfile(p.name),
                            ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../data/server_connection.dart';

class ServerConnectionPage extends StatefulWidget {
  const ServerConnectionPage(
      {super.key,
      required this.onConnect,
      this.network = const ServerConnection()});
  final ServerConnection network;
  final void Function(Uri) onConnect;

  @override
  State<ServerConnectionPage> createState() => _ServerConnectionPageState();
}

class _ServerConnectionPageState extends State<ServerConnectionPage> {
  final ip = TextEditingController();
  final port = TextEditingController(text: '8000');
  bool busy = false;
  String status = '';
  List<Uri> candidates = [];
  Uri? verified;

  @override
  void initState() {
    super.initState();
    _discover();
  }

  @override
  void dispose() {
    ip.dispose();
    port.dispose();
    super.dispose();
  }

  void _fill(Uri uri) {
    ip.text = uri.host;
    port.text = uri.port.toString();
    verified = null;
  }

  Future<void> _discover() async {
    setState(() {
      busy = true;
      verified = null;
      candidates = [];
      status = '正在查找同一热点上的教学服务…';
    });
    try {
      final saved = await widget.network.saved();
      if (!mounted) return;
      if (saved != null && ip.text.isEmpty) _fill(saved);
      final found = await widget.network.discover();
      if (!mounted) return;
      candidates = found;
      Uri? selected;
      if (found.length == 1) {
        selected = found.first;
      } else if (found.isEmpty || found.contains(saved)) {
        selected = saved;
      }
      if (selected != null) {
        _fill(selected);
        await _test(selected, found.isEmpty ? '上次保存的地址' : '发现教学服务');
      } else {
        status = found.isEmpty
            ? '未发现教学服务。可输入 Mac 启动终端显示的 IP 和端口。'
            : '发现多台教学服务器，请点选要连接的地址。';
      }
    } catch (_) {
      status = '自动发现暂不可用，请手动输入地址并测试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _test(Uri uri, String label) async {
    verified = null;
    try {
      final mode = await widget.network.test(uri);
      if (!mounted) return;
      verified = uri;
      status = '$label · 连接成功（${mode == 'agent' ? 'Agent' : mode} 模式）';
    } catch (_) {
      if (mounted) status = '无法验证 ${uri.host}:${uri.port}。请检查服务是否启动、两台设备是否能互访。';
    }
  }

  Future<void> _apply({bool save = false, bool enter = false}) async {
    setState(() => busy = true);
    Uri? target;
    try {
      final uri = teachingEndpoint(ip.text, port.text);
      if (enter || !save) await _test(uri, '教学服务');
      if (!mounted) return;
      if (enter && verified != uri) return;
      if (save || enter) {
        await widget.network.save(uri);
        if (!mounted) return;
        if (enter) {
          target = uri;
        } else {
          status = '已保存 ${uri.host}:${uri.port}。';
        }
      }
    } on FormatException catch (e) {
      verified = null;
      status = e.message;
    } catch (_) {
      status = '保存失败，请重试。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && target != null) widget.onConnect(target);
  }

  void _edited(String _) => setState(() {
        verified = null;
        status = '地址已修改，可以测试或保存。';
      });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('教学服务器')),
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('连接教学服务',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  const Text('将平板与 Mac 连到同一热点，然后在 Mac 上启动教学服务。'),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                      onPressed: busy ? null : _discover,
                      icon: const Icon(Icons.wifi_find),
                      label: const Text('重新发现')),
                  if (candidates.length > 1)
                    Wrap(spacing: 8, children: [
                      for (final uri in candidates)
                        ActionChip(
                            label: Text('${uri.host}:${uri.port}'),
                            onPressed: busy
                                ? null
                                : () {
                                    _fill(uri);
                                    _apply();
                                  })
                    ]),
                  const SizedBox(height: 12),
                  TextField(
                      controller: ip,
                      enabled: !busy,
                      onChanged: _edited,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration:
                          const InputDecoration(labelText: 'Mac 的 IPv4 地址')),
                  TextField(
                      controller: port,
                      enabled: !busy,
                      onChanged: _edited,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '端口')),
                  const SizedBox(height: 12),
                  Semantics(liveRegion: true, child: Text(status)),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, children: [
                    OutlinedButton(
                        onPressed: busy ? null : () => _apply(),
                        child: const Text('测试连接')),
                    TextButton(
                        onPressed: busy ? null : () => _apply(save: true),
                        child: const Text('保存地址')),
                  ]),
                  FilledButton(
                      onPressed: busy || verified == null
                          ? null
                          : () => _apply(enter: true),
                      child: const Text('进入应用')),
                ],
              )),
        ))),
      );
}

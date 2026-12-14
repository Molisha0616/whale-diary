import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../../app_settings.dart';
import '../../services/asr_service.dart';
import '../../services/backup_service.dart';
import '../../services/fish_service.dart';
import '../../services/restore_service.dart';
import '../../services/report_service.dart';
import '../../store/app_db.dart';
import '../widgets/glass_panel.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _secure = const FlutterSecureStorage();
  final _keyCtrl = TextEditingController();
  final _modelCtrl = TextEditingController(text: 'deepseek-flash');
  final _baseCtrl = TextEditingController(text: 'https://api.deepseek.com');
  final _picker = ImagePicker();

  bool _hasKey = false;
  bool _generating = false;
  bool _photosInReport = true;
  String? _modelName;
  bool _importing = false;
  bool _backingUp = false;
  bool _restoring = false;
  bool _cleaning = false;
  String _testResult = '';
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    _modelCtrl.dispose();
    _baseCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final key = await _secure.read(key: 'api_key');
    final model = await AppDb.instance.getSetting('api_model');
    final base = await AppDb.instance.getSetting('api_base');
    final photos = await AppDb.instance.getSetting('report_photos');
    final modelName = await AsrService.currentModelName();
    if (!mounted) return;
    setState(() {
      _hasKey = key != null && key.isNotEmpty;
      if (model != null && model.isNotEmpty) _modelCtrl.text = model;
      if (base != null && base.isNotEmpty) _baseCtrl.text = base;
      _photosInReport = photos != '0';
      _modelName = modelName;
    });
  }

  Future<void> _saveKey() async {
    final v = _keyCtrl.text.trim();
    if (v.isEmpty) return;
    await _secure.write(key: 'api_key', value: v);
    _keyCtrl.clear();
    setState(() => _hasKey = true);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('密钥已保存到系统 KeyStore')));
  }

  Future<void> _clearKey() async {
    await _secure.delete(key: 'api_key');
    setState(() {
      _hasKey = false;
      _testResult = '';
    });
  }

  Future<String> _test() async {
    final key = await _secure.read(key: 'api_key') ?? _keyCtrl.text.trim();
    final base = _baseCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    await AppDb.instance.setSetting('api_model', model);
    await AppDb.instance.setSetting('api_base', base);
    if (key.isEmpty) return '没有密钥，先填一个再测';
    try {
      final resp = await http
          .get(Uri.parse('$base/models'),
              headers: {'Authorization': 'Bearer $key'})
          .timeout(const Duration(seconds: 12));
      return resp.statusCode == 200
          ? '连接成功（HTTP 200，模型 $model）'
          : '连接失败：HTTP ${resp.statusCode}';
    } catch (e) {
      return '连接失败：${e.runtimeType}';
    }
  }

  Future<void> _pickBackground() async {
    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
      maxWidth: 1600,
    );
    if (picked == null) return;
    await AppSettings.importBackground(picked.path);
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bg = AppSettings.bgImage.value;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
        children: [
          _section('外 观'),
          const SizedBox(height: 8),
          _card([
            _row(
              '字号',
              value: _fontLabel(AppSettings.fontScale.value),
              onTap: _openFontDialog,
            ),
            _row(
              '背景照片',
              value: bg == null ? '未设置' : '已设置',
              onTap: _pickBackground,
            ),
            if (bg != null)
              _row(
                '背景明暗',
                value: '${(AppSettings.bgOverlay.value * 100).round()}%',
                onTap: _openOverlayDialog,
              ),
            if (bg != null)
              _row(
                '移除背景',
                onTap: () async {
                  await AppSettings.clearBackground();
                  if (mounted) setState(() {});
                },
              ),
          ]),
          const SizedBox(height: 22),
          _section('模 型'),
          const SizedBox(height: 8),
          _card([
            _row(
              'API Key',
              value: _hasKey ? '已设置' : '未设置',
              onTap: _openKeyDialog,
            ),
            _row(
              '模型',
              value: _modelCtrl.text,
              onTap: _openModelDialog,
            ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Text('报告带图', style: TextStyle(fontSize: 14.5)),
                  const Spacer(),
                  Switch(
                    value: _photosInReport,
                    onChanged: (v) async {
                      setState(() => _photosInReport = v);
                      await AppDb.instance
                          .setSetting('report_photos', v ? '1' : '0');
                    },
                  ),
                ],
              ),
            ),
            _row(
              '生成今天的日报（预览）',
              onTap: _generating ? null : _generatePreview,
            ),
            _row(
              '看她怎么想的',
              value: '最近 20 次',
              onTap: _showFishLog,
            ),
          ]),
          const SizedBox(height: 22),
          _section('语 音'),
          const SizedBox(height: 8),
          _card([
            _row(
              '语音模型',
              value: _modelName == null ? '未导入' : '已导入',
              onTap: _openSpeechDialog,
            ),
          ]),
          const SizedBox(height: 22),
          _section('数 据'),
          const SizedBox(height: 8),
          _card([
            _row(
              '备份',
              value: _backingUp ? '打包中…' : '导出 zip',
              onTap: _backingUp ? null : _exportBackup,
            ),
            _row(
              '恢复',
              value: _restoring ? '恢复中…' : '从 zip 恢复',
              onTap: _restoring ? null : _restoreBackup,
            ),
          ]),
          const SizedBox(height: 22),
          Text(
            '鲸鱼日记 2.0.0 · 全本地存储，照片在 App 私有目录，密钥在系统 KeyStore。',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              height: 1.6,
              color: Colors.white.withValues(alpha: 0.35),
            ),
          ),
        ],
      ),
    );
  }

  String _fontLabel(double v) {
    if ((v - 1.0).abs() < 0.01) return '小';
    if ((v - 1.26).abs() < 0.01) return '大';
    return '标准';
  }

  Widget _card(List<Widget> children) {
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(Container(height: 1, color: const Color(0x0FFFFFFF)));
      }
      items.add(children[i]);
    }
    return GlassPanel(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
      blur: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      ),
    );
  }

  Widget _row(String title,
      {String? value, VoidCallback? onTap, Widget? trailing}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 15),
        child: Row(
          children: [
            Text(title, style: const TextStyle(fontSize: 14.5)),
            const Spacer(),
            if (value != null)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 13,
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ),
            if (trailing != null) trailing,
            if (onTap != null)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(Icons.chevron_right,
                    size: 18, color: Colors.white.withValues(alpha: 0.3)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _openFontDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('字号'),
        content: _fontRow(),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('完成'),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openOverlayDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('背景明暗'),
        content: _overlayRow(),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('完成'),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openKeyDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('API Key'),
        content: TextField(
          controller: _keyCtrl,
          obscureText: true,
          decoration: InputDecoration(
            labelText: _hasKey ? '已保存（输入新的可替换）' : '填入 API Key',
            hintText: 'sk-…',
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _hasKey
                ? () async {
                    await _clearKey();
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  }
                : null,
            child: const Text('清空'),
          ),
          TextButton(
            onPressed: () async {
              await _saveKey();
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openModelDialog() async {
    var testing = false;
    var result = '';
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('模型'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _modelCtrl,
                decoration: const InputDecoration(
                  labelText: '模型名（官方：deepseek-flash）',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _baseCtrl,
                decoration: const InputDecoration(
                  labelText: '接口地址',
                  isDense: true,
                ),
              ),
              if (result.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    result,
                    style: TextStyle(
                      fontSize: 12,
                      color: result.startsWith('连接成功')
                          ? const Color(0xFF6FCF97)
                          : Colors.white.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: testing
                  ? null
                  : () async {
                      setLocal(() {
                        testing = true;
                        result = '测试中…';
                      });
                      final r = await _test();
                      if (ctx.mounted) {
                        setLocal(() {
                          testing = false;
                          result = r;
                        });
                      }
                    },
              child: Text(testing ? '测试中…' : '测试连接'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openSpeechDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('语音模型'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _modelName == null ? '未导入' : '当前：$_modelName',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.6),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '导入官方大模型 vosk-model-cn-0.22.zip（约 1.3GB），解压后占 2GB 左右，'
              '导入时别退出，几分钟。',
              style: TextStyle(
                fontSize: 11,
                height: 1.5,
                color: Colors.white.withValues(alpha: 0.4),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.maxFinite,
              child: OutlinedButton.icon(
                onPressed: _importing
                    ? null
                    : () async {
                        Navigator.of(ctx).pop();
                        await _importModel();
                      },
                icon: const Icon(Icons.memory_outlined, size: 18),
                label:
                    Text(_importing ? '导入中…' : '导入语音模型（.zip）'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.maxFinite,
              child: OutlinedButton.icon(
                onPressed: _cleaning
                    ? null
                    : () async {
                        Navigator.of(ctx).pop();
                        await _cleanupStorage();
                      },
                icon: const Icon(Icons.cleaning_services_outlined, size: 18),
                label: Text(_cleaning ? '清理中…' : '清理旧模型与缓存'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _restoreBackup() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: false,
    );
    final path = picked?.files.single.path;
    if (path == null) return;
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0E1620),
        title: const Text('覆盖本机数据？'),
        content: const Text('恢复会用备份里的内容替换现在这台手机上的记录、照片、评论和报告。做了就回不去，建议先导出一份当前的。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('覆盖恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _restoring = true);
    try {
      final msg = await RestoreService.restore(path);
      if (!mounted) return;
      setState(() => _restoring = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _restoring = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('恢复失败：$e')));
    }
  }
  Future<void> _exportBackup() async {
    setState(() => _backingUp = true);
    try {
      final file = await BackupService.create();
      if (!mounted) return;
      setState(() => _backingUp = false);
      await Share.shareXFiles([XFile(file.path)], text: '鲸鱼日记备份');
    } catch (e) {
      if (!mounted) return;
      setState(() => _backingUp = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }
  Future<void> _cleanupStorage() async {
    setState(() => _cleaning = true);
    final freed = await AsrService.cleanupOldModels();
    final name = await AsrService.currentModelName();
    if (!mounted) return;
    setState(() {
      _cleaning = false;
      _modelName = name;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('清理完成，删掉 $freed 项')),
    );
  }
  Future<void> _importModel() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: false,
    );
    final path = picked?.files.single.path;
    if (path == null) return;
    setState(() => _importing = true);
    final dir = await AsrService.importZip(path);
    if (!mounted) return;
    setState(() => _importing = false);
    if (dir == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('导入失败：zip 里没找到 am/final.mdl')),
      );
      return;
    }
    final name = await AsrService.currentModelName();
    if (!mounted) return;
    setState(() => _modelName = name);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(name == null ? '导入完成但目录校验失败，请再试一次' : '模型已导入：$name'),
      ),
    );
  }
  Future<void> _showFishLog() async {
    List<String> logs;
    try {
      logs = await FishService.instance.debugLogs();
    } catch (e) {
      logs = ['读日志失败：$e'];
    }
    if (!mounted) return;
    await _showTextDialog(
      '她怎么想的',
      logs.isEmpty
          ? '还没有记录。\n\n你在任意一条记录下面回一句，她说完话之后，这里就会有她的思考链和回复。'
          : logs.join('\n\n———\n\n'),
    );
  }

  Future<void> _showTextDialog(String title, String body) async {
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0E1620),
        title: Text(title, style: const TextStyle(fontSize: 15)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(body,
                style: const TextStyle(fontSize: 12, height: 1.6)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  Future<void> _generatePreview() async {
    if (_generating) return;
    setState(() => _generating = true);
    ReportResult r;
    try {
      r = await ReportService.instance.generateDaily(DateTime.now());
    } catch (e) {
      if (!mounted) return;
      setState(() => _generating = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('生成失败：$e')));
      return;
    }
    if (!mounted) return;
    setState(() => _generating = false);
    if (!r.ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.body)));
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0E1620),
        title: const Text('今天的日报（预览）'),
        content: SingleChildScrollView(
          child: SelectableText(r.body,
              style: const TextStyle(fontSize: 14, height: 1.6)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
  Widget _section(String text) => Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 2,
          color: Color(0xFF8FE3FF),
        ),
      );

  Widget _fontRow() {
    return ValueListenableBuilder<double>(
      valueListenable: AppSettings.fontScale,
      builder: (context, current, _) => Wrap(
        spacing: 8,
        children: [
          for (final (label, v) in [('小', 1.0), ('中', 1.12), ('大', 1.26)])
            ChoiceChip(
              label: Text(label),
              selected: (current - v).abs() < 0.01,
              onSelected: (_) => AppSettings.setFontScale(v),
            ),
        ],
      ),
    );
  }

  Widget _overlayRow() {
    const options = [
      ('极低', 0.2),
      ('低', 0.35),
      ('中', 0.5),
      ('高', 0.65),
      ('极高', 0.8),
    ];
    return ValueListenableBuilder<double>(
      valueListenable: AppSettings.bgOverlay,
      builder: (context, current, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, v) in options)
            ChoiceChip(
              label: Text(label),
              selected: (current - v).abs() < 0.01,
              onSelected: (_) => AppSettings.setOverlay(v),
            ),
        ],
      ),
    );
  }

  Widget _bgRow() {
    final bg = AppSettings.bgImage.value;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: bg == null
              ? Container(
                  width: 64,
                  height: 64,
                  color: const Color(0xFF1C1C1C),
                  child: const Icon(Icons.image_outlined, size: 20),
                )
              : Image.file(File(bg),
                  width: 64,
                  height: 64,
                  cacheWidth: 192,
                  cacheHeight: 192,
                  fit: BoxFit.cover),
        ),
        const SizedBox(width: 12),
        TextButton(onPressed: _pickBackground, child: const Text('选择背景')),
        TextButton(
          onPressed: bg == null
              ? null
              : () async {
                  await AppSettings.clearBackground();
                  setState(() {});
                },
          child: const Text('移除'),
        ),
      ],
    );
  }
}














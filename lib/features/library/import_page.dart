import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'import_service.dart';
import 'library_providers.dart';

/// 导入页：选择音频，再选择字幕（三种方式之一，可不选）。
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key, this.initialAudio, this.initialSubtitle});

  /// 从系统「用其他应用打开 / 分享」传入的初始音频文件。
  final File? initialAudio;

  /// 从系统「用其他应用打开 / 分享」传入的初始字幕文件。
  final File? initialSubtitle;

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

enum _SubMode { none, bilingual, separate }

class _ImportPageState extends ConsumerState<ImportPage> {
  final _titleCtl = TextEditingController();
  File? _audio, _both, _en, _zh;
  _SubMode _mode = _SubMode.bilingual;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _audio = widget.initialAudio;
    _both = widget.initialSubtitle;
    if (_audio != null) {
      _titleCtl.text = p.basenameWithoutExtension(_audio!.path);
    }
  }

  @override
  void dispose() {
    _titleCtl.dispose();
    super.dispose();
  }

  Future<File?> _pick(List<String> exts) async {
    try {
      // 部分系统对自定义扩展名过滤支持不好，所以字幕用「任意文件」再自行校验。
      final res = await FilePicker.pickFile(
        type: exts == ImportService.audioExtensions
            ? FileType.audio
            : FileType.any,
      );
      final path = res?.path;
      if (path == null) return null;
      final rawExt = p.extension(path).toLowerCase();
      final ext = rawExt.startsWith('.') ? rawExt.substring(1) : rawExt;
      if (exts != ImportService.audioExtensions && !exts.contains(ext)) {
        _toast('请选择 ${exts.join(' / ')} 格式的字幕文件');
        return null;
      }
      return File(path);
    } catch (_) {
      _toast('无法打开文件选择器，请检查权限后重试');
      return null;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _submit() async {
    final audio = _audio;
    if (audio == null) return;
    setState(() => _busy = true);
    try {
      final service = await ref.read(importServiceProvider.future);
      await service.import(
        audio: audio,
        title: _titleCtl.text,
        bilingualSubtitle: _mode == _SubMode.bilingual ? _both : null,
        englishSubtitle: _mode == _SubMode.separate ? _en : null,
        chineseSubtitle: _mode == _SubMode.separate ? _zh : null,
      );
      if (mounted) Navigator.of(context).pop();
    } on ImportException catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _toast(e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _busy = false);
        _toast('导入失败，请确认文件完整可读后重试');
      }
    }
  }

  String _name(File? f) => f == null ? '未选择' : p.basename(f.path);

  Widget _pickerTile(
    String label,
    File? file,
    void Function(File) onPicked,
    List<String> exts, {
    VoidCallback? onClear,
  }) {
    return ListTile(
      title: Text(label),
      subtitle: Text(_name(file)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (file != null && onClear != null)
            IconButton(
              tooltip: '清除已选文件',
              icon: const Icon(Icons.close, size: 18),
              onPressed: _busy ? null : onClear,
            ),
          const Icon(Icons.folder_open),
        ],
      ),
      onTap: _busy
          ? null
          : () async {
              final f = await _pick(exts);
              if (f != null && mounted) setState(() => onPicked(f));
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导入音频')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _pickerTile('音频文件（必选）', _audio, (f) {
            _audio = f;
            if (_titleCtl.text.isEmpty) {
              _titleCtl.text = p.basenameWithoutExtension(f.path);
            }
          }, ImportService.audioExtensions),
          TextField(
            controller: _titleCtl,
            decoration: const InputDecoration(labelText: '标题'),
          ),
          const SizedBox(height: 24),
          Text('字幕（可选）', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<_SubMode>(
            segments: const [
              ButtonSegment(value: _SubMode.bilingual, label: Text('单文件')),
              ButtonSegment(value: _SubMode.separate, label: Text('中英分开')),
              ButtonSegment(value: _SubMode.none, label: Text('不导入')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          if (_mode == _SubMode.bilingual)
            _pickerTile(
              '字幕文件（可含中英双语）',
              _both,
              (f) => _both = f,
              ImportService.subtitleExtensions,
              onClear: () => setState(() => _both = null),
            ),
          if (_mode == _SubMode.separate) ...[
            _pickerTile(
              '英文字幕',
              _en,
              (f) => _en = f,
              ImportService.subtitleExtensions,
              onClear: () => setState(() => _en = null),
            ),
            _pickerTile(
              '中文字幕',
              _zh,
              (f) => _zh = f,
              ImportService.subtitleExtensions,
              onClear: () => setState(() => _zh = null),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _audio == null || _busy ? null : _submit,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('导入'),
          ),
        ],
      ),
    );
  }
}

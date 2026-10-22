import 'package:flutter/material.dart';

import '../data/backup_saver.dart';
import '../data/local_backup_service.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({required this.service, required this.saver, super.key});
  final LocalBackupService service;
  final BackupSaver saver;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  List<Map<String, Object?>>? _trips;
  final _selected = <String>{};
  bool _photos = false, _videos = false, _busy = false, _saving = false;
  String _destination = '', _notice = '';
  BackupCancellation? _cancel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final trips = await widget.service.candidates();
      final destination = await widget.saver.destination();
      if (!mounted) return;
      setState(() {
        _trips = trips;
        _destination = destination;
      });
    } catch (_) {
      if (mounted) setState(() => _notice = '暂时无法读取备份范围或保存位置，请返回后重试');
    }
  }

  Future<void> _export() async {
    if (_busy) return;
    final cancel = BackupCancellation();
    BackupArtifact? prepared;
    setState(() {
      _busy = true;
      _cancel = cancel;
      _notice = '正在准备一致快照';
    });
    try {
      final artifact = await widget.service.create(
        BackupSelection(Set.of(_selected), photos: _photos, videos: _videos),
        cancellation: cancel,
        progress: (message) {
          if (mounted) setState(() => _notice = message);
        },
      );
      prepared = artifact;
      cancel.check();
      if (!mounted) return;
      final size = await artifact.file.length();
      if (!mounted) return;
      setState(() {
        _saving = true;
        _notice = '备份已校验，实际容量 ${_size(size)}，正在保存';
      });
      final location = await widget.saver.save(artifact);
      if (!mounted) return;
      final omitted = artifact.manifest['excludedCovers'] as int;
      setState(
        () => _notice = location == null
            ? '已取消保存，未导出备份'
            : '已导出并校验\n${_size(size)}\n保存位置：$location\n'
                  '${_photos ? '包含照片' : '不含照片'}，${_videos ? '包含视频' : '不含视频'}'
                  '${omitted > 0 ? '\n$omitted 项封面关联因未选素材或已失效而未包含' : ''}',
      );
    } on BackupException catch (error) {
      if (mounted) setState(() => _notice = error.message);
    } catch (_) {
      if (mounted) setState(() => _notice = '系统保存未完成，未导出；目标位置可能留有不完整文件，请检查后重试');
    } finally {
      if (prepared != null) await widget.service.discard(prepared);
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
          _cancel = null;
        });
      }
    }
  }

  String _size(int bytes) =>
      '${(bytes / 1048576).toStringAsFixed(2)} MiB（$bytes 字节）';

  @override
  void dispose() {
    _cancel?.cancelled = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('本地备份')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('选择已结束旅程。正在记录或暂停的旅程请先结束，再返回本页'),
            const SizedBox(height: 12),
            if (_trips == null && _notice.isEmpty)
              const LinearProgressIndicator(),
            if (_trips?.isEmpty ?? false) const Text('没有可备份的旅程'),
            for (final trip in _trips ?? <Map<String, Object?>>[])
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(trip['title'] as String),
                subtitle: Text(trip['status'] == 'ENDED' ? '已结束' : '未结束，暂不可备份'),
                value: _selected.contains(trip['id']),
                onChanged: _busy || trip['status'] != 'ENDED'
                    ? null
                    : (value) => setState(() {
                        if (value == true) {
                          _selected.add(trip['id'] as String);
                        } else {
                          _selected.remove(trip['id']);
                        }
                      }),
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('包含照片原件'),
              value: _photos,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _photos = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('包含视频原件'),
              value: _videos,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _videos = value),
            ),
            const Text(
              '总会包含选中旅程的文字、地点、轨迹与分段、时间、城市标签和所选媒体的排序。未选媒体及其封面关联不包含；已删除内容、缓存和采集运行状态不包含',
            ),
            const SizedBox(height: 12),
            const Text(
              '备份未加密，可能包含私人文字、精确位置、照片和视频，请妥善保存。容量以生成后实际字节数为准，本机需容纳准备文件及保存副本，最大 20 GiB',
            ),
            const SizedBox(height: 12),
            Text('输出位置：$_destination'),
            const SizedBox(height: 12),
            if (_busy) const LinearProgressIndicator(),
            SelectableText(_notice, key: const Key('backup-notice')),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy || _selected.isEmpty ? null : _export,
              child: Text(_busy ? '正在处理' : '生成并保存备份'),
            ),
            if (_busy && !_saving)
              TextButton(
                onPressed: () => setState(() {
                  _cancel?.cancelled = true;
                  _notice = '正在取消，等待当前文件读取结束';
                }),
                child: const Text('取消备份'),
              ),
            if (_saving) const Text('正在写入并校验保存文件；如弹出系统保存窗口，可在窗口中取消。请勿关闭应用'),
          ],
        ),
      ),
    ),
  );
}

import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'family_care.dart';

/// Records family messages as small AAC files in the app's own folder and
/// plays them back.
class DeviceVoiceNotes implements VoiceNoteDevice {
  AudioRecorder? _recorder;
  AudioPlayer? _player;

  @override
  bool get available => !kIsWeb;

  @override
  Future<bool> start() async {
    if (!available) return false;
    final recorder = _recorder ??= AudioRecorder();
    if (!await recorder.hasPermission()) return false;
    final folder = Directory(
      '${(await getApplicationDocumentsDirectory()).path}/family_voice',
    );
    await folder.create(recursive: true);
    final path =
        '${folder.path}/note_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await recorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000),
      path: path,
    );
    return true;
  }

  @override
  Future<String?> stop() async {
    final path = await _recorder?.stop();
    if (path == null) return null;
    final file = File(path);
    if (!await file.exists() || await file.length() < 1000) return null;
    return path;
  }

  @override
  Future<void> play(String path) async {
    if (!available || !await File(path).exists()) return;
    final player = _player ??= AudioPlayer();
    await player.stop();
    final done = player.onPlayerComplete.first;
    await player.play(DeviceFileSource(path, mimeType: 'audio/mp4'));
    await done.timeout(const Duration(seconds: 70), onTimeout: () {});
  }

  @override
  Future<void> stopPlaying() async => _player?.stop();

  @override
  Future<void> delete(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}

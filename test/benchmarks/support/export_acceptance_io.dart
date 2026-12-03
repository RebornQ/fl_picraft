import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_picraft/features/export/data/datasources/batch_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/datasources/desktop_directory_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/datasources/file_writer_io.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';

class AcceptancePlatform {
  static Future<Uint8List> loadFixture(String path) =>
      File('test/$path').readAsBytes();

  final _dir = Directory.systemTemp.createTempSync('picraft-acceptance-');
  final outputSizes = <int>[];
  Timer? _sampling;
  int _sampledRss = 0;
  int _writeUs = 0;

  BatchPersistAdapter get batchAdapter => DesktopDirectoryPersistAdapter(
    directoryPicker: ({dialogTitle}) async => _dir.path,
    fileWriter: _write,
  );

  void beginPhase() {
    outputSizes.clear();
    _writeUs = 0;
    _sampledRss = ProcessInfo.currentRss;
    _sampling = Timer.periodic(
      const Duration(milliseconds: 25),
      (_) => _sample(),
    );
  }

  Future<Map<String, int>> endPhase() async {
    _sample();
    _sampling?.cancel();
    return {
      'file_write_us': _writeUs,
      'payload_bytes': outputSizes.fold<int>(0, (sum, bytes) => sum + bytes),
      'process_rss_sampled_bytes': _sampledRss,
      'process_rss_high_water_bytes': ProcessInfo.maxRss,
    };
  }

  Future<SaveResult> persistSingle(
    Uint8List bytes,
    ExportFormat format,
    String fileName,
  ) async {
    final path = '${_dir.path}${Platform.pathSeparator}$fileName';
    await _write(path, bytes);
    return SaveSuccess(location: path);
  }

  Future<void> _write(String path, Uint8List bytes) async {
    final clock = Stopwatch()..start();
    await writeFileBytes(path, bytes);
    _writeUs += clock.elapsedMicroseconds;
    outputSizes.add(bytes.length);
  }

  void _sample() {
    final rss = ProcessInfo.currentRss;
    if (rss > _sampledRss) _sampledRss = rss;
  }

  Future<void> dispose() async {
    _sampling?.cancel();
    await _dir.delete(recursive: true);
  }
}

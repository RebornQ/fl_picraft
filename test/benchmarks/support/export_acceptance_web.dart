import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fl_picraft/features/export/data/datasources/batch_persist_adapter.dart';
import 'package:fl_picraft/features/export/data/datasources/web_blob_download_datasource.dart';
import 'package:fl_picraft/features/export/data/datasources/web_zip_composer.dart';
import 'package:fl_picraft/features/export/data/datasources/web_zip_persist_adapter.dart';
import 'package:fl_picraft/features/export/domain/entities/export_format.dart';
import 'package:fl_picraft/features/export/domain/entities/save_result.dart';
import 'package:web/web.dart' as web;

class AcceptancePlatform {
  static Future<Uint8List> loadFixture(String path) async {
    // flutter test's web server serves the contents of test/ at its root.
    final url = Uri.parse(web.window.location.origin).resolve('/$path');
    final response = await web.window.fetch(url.toString().toJS).toDart;
    if (!response.ok) {
      throw StateError('Benchmark fixture $path: HTTP ${response.status}');
    }
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  }

  AcceptancePlatform() {
    if (web.PerformanceObserver.supportedEntryTypes.toDart.any(
      (type) => type.toDart == 'longtask',
    )) {
      _observer = web.PerformanceObserver(
        (web.PerformanceObserverEntryList entries, web.PerformanceObserver _) {
          _tasks.addAll(entries.getEntries().toDart);
        }.toJS,
      )..observe(web.PerformanceObserverInit(type: 'longtask'));
    }
    _preventDownload = (web.Event event) {
      if (event.target case final target?
          when target.isA<web.HTMLAnchorElement>()) {
        final link = target as web.HTMLAnchorElement;
        if (link.download.isNotEmpty && link.href.startsWith('blob:')) {
          event.preventDefault();
          _downloadClicks++;
        }
      }
    }.toJS;
    web.document.addEventListener('click', _preventDownload);
  }

  final outputSizes = <int>[];
  final _tasks = <web.PerformanceEntry>[];
  late final JSFunction _preventDownload;
  web.PerformanceObserver? _observer;
  Timer? _sampling;
  double _start = 0;
  double _lastSample = 0;
  double _maxSampleGap = 0;
  int? _sampledHeap;
  int _downloadClicks = 0;
  int _zipUs = 0;
  int _blobUs = 0;

  BatchPersistAdapter get batchAdapter => WebZipPersistAdapter(
    zipComposer: ({required entries, required rootFolder}) {
      final clock = Stopwatch()..start();
      final zip = composeZip(entries: entries, rootFolder: rootFolder);
      _zipUs += clock.elapsedMicroseconds;
      return zip;
    },
    downloader: _download,
  );

  void beginPhase() {
    outputSizes.clear();
    _tasks.clear();
    _observer?.takeRecords();
    _zipUs = 0;
    _blobUs = 0;
    _downloadClicks = 0;
    _sampledHeap = null;
    _maxSampleGap = 0;
    _start = _lastSample = web.window.performance.now();
    _sample();
    _sampling = Timer.periodic(
      const Duration(milliseconds: 25),
      (_) => _sample(),
    );
  }

  Future<Map<String, int?>> endPhase() async {
    final end = web.window.performance.now();
    _sample();
    _sampling?.cancel();
    // Long-task entries arrive after the event-loop task has actually ended.
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final pending = _observer?.takeRecords();
    if (pending != null) _tasks.addAll(pending.toDart);
    final tasks = _tasks.where(
      (task) => task.startTime < end && task.startTime + task.duration > _start,
    );
    final worst = tasks.fold<double>(
      0,
      (max, task) => math.max(max, task.duration),
    );
    return {
      'long_task_count': _observer == null ? null : tasks.length,
      'long_task_max_us': _observer == null ? null : (worst * 1000).round(),
      'timer_max_gap_us': (_maxSampleGap * 1000).round(),
      'js_heap_sampled_bytes': _sampledHeap,
      'zip_us': _zipUs,
      'blob_dispatch_us': _blobUs,
      'payload_bytes': outputSizes.fold<int>(0, (sum, bytes) => sum + bytes),
    };
  }

  Future<SaveResult> persistSingle(
    Uint8List bytes,
    ExportFormat format,
    String fileName,
  ) => _download(bytes, fileName, format.mimeType);

  Future<SaveResult> _download(
    Uint8List bytes,
    String fileName,
    String mimeType,
  ) async {
    final clock = Stopwatch()..start();
    final previousClicks = _downloadClicks;
    final result = await const WebBlobDownloadDataSource().save(
      bytes,
      fileName: fileName,
      mimeType: mimeType,
    );
    _blobUs += clock.elapsedMicroseconds;
    if (result is SaveSuccess && _downloadClicks - previousClicks != 1) {
      throw StateError('Expected exactly one browser download dispatch.');
    }
    outputSizes.add(bytes.length);
    return result;
  }

  void _sample() {
    final now = web.window.performance.now();
    _maxSampleGap = math.max(_maxSampleGap, now - _lastSample);
    _lastSample = now;
    // Chromium exposes only a deprecated, coarse JS-heap sample here. It
    // excludes WASM/GPU allocations and cannot sample within a blocked task.
    final memory = web.window.performance.getProperty<JSObject?>('memory'.toJS);
    final bytes = memory
        ?.getProperty<JSNumber>('usedJSHeapSize'.toJS)
        .toDartInt;
    if (bytes != null && bytes > (_sampledHeap ?? 0)) _sampledHeap = bytes;
  }

  void dispose() {
    _sampling?.cancel();
    _observer?.disconnect();
    web.document.removeEventListener('click', _preventDownload);
  }
}

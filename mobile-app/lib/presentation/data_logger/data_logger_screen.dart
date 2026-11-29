// Ahmed — Data logger screen (FR-18): pick a label, record, stop. Each
// recording becomes one labeled CSV used to build the dataset.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../application/app_services.dart';
import '../../services/logging/data_logger.dart';

class DataLoggerScreen extends StatefulWidget {
  const DataLoggerScreen({super.key});

  @override
  State<DataLoggerScreen> createState() => _DataLoggerScreenState();
}

class _DataLoggerScreenState extends State<DataLoggerScreen> {
  late final DataLogger _logger = DataLogger(context.read<AppServices>().drivingDetector);
  String _label = DataLogger.labels.first;
  List<File> _files = [];
  Timer? _tick;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final f = await _logger.recordings();
      if (mounted) setState(() => _files = f);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _toggle() async {
    try {
      if (_logger.isRecording) {
        _tick?.cancel();
        await _logger.stop();
        await _refresh();
      } else {
        await _logger.start(_label);
        _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
          if (mounted) setState(() {});
        });
      }
      if (mounted) setState(() => _error = null);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _logger.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final recording = _logger.isRecording;
    return Scaffold(
      appBar: AppBar(title: const Text('Data logger')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Records accelerometer, gyroscope and GPS speed as a labeled CSV '
            'for the dataset. Start the recording just before the maneuver.',
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _label,
            decoration: const InputDecoration(
              labelText: 'Label',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final l in DataLogger.labels) DropdownMenuItem(value: l, child: Text(l)),
            ],
            onChanged: recording ? null : (v) => setState(() => _label = v!),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: recording ? Colors.red : Colors.green,
              minimumSize: const Size.fromHeight(52),
            ),
            icon: Icon(recording ? Icons.stop_circle : Icons.fiber_manual_record),
            label: Text(recording
                ? 'STOP — ${_logger.rows} rows (${_logger.label})'
                : 'RECORD $_label'),
            onPressed: _toggle,
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          Text('Recordings (${_files.length})', style: Theme.of(context).textTheme.titleMedium),
          for (final f in _files)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.description_outlined),
              title: Text(f.path.split(Platform.pathSeparator).last),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  await _logger.delete(f);
                  await _refresh();
                },
              ),
            ),
        ],
      ),
    );
  }
}

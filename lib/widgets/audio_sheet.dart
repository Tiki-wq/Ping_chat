import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;

import '../theme.dart';
import 'menu.dart';

/// Lets you choose the speaker and microphone during a call.
Future<void> showAudioSheet(
  BuildContext context, {
  required double volume,
  required ValueChanged<double> onVolume,
  required Future<bool> Function(String deviceId) onOutput,
  Future<bool> Function(String deviceId)? onMicrophone,
}) =>
    showPingSheet<void>(
      context,
      title: 'Sound',
      builder: (_) => _AudioSheet(
        volume: volume,
        onVolume: onVolume,
        onOutput: onOutput,
        onMicrophone: onMicrophone,
      ),
    );

/// What you picked before, so the sheet shows it when you open it again.
String? _output;
String? _microphone;

class _AudioSheet extends StatefulWidget {
  const _AudioSheet({
    required this.volume,
    required this.onVolume,
    required this.onOutput,
    required this.onMicrophone,
  });

  final double volume;
  final ValueChanged<double> onVolume;
  final Future<bool> Function(String deviceId) onOutput;
  final Future<bool> Function(String deviceId)? onMicrophone;

  @override
  State<_AudioSheet> createState() => _AudioSheetState();
}

class _AudioSheetState extends State<_AudioSheet> {
  late double _volume = widget.volume;
  List<rtc.MediaDeviceInfo>? _devices;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var found = <rtc.MediaDeviceInfo>[];
    try {
      found = await rtc.navigator.mediaDevices.enumerateDevices();
    } catch (_) {}
    if (mounted) setState(() => _devices = found);
  }

  Future<void> _use(String id, {required bool isOutput}) async {
    final worked =
        isOutput ? await widget.onOutput(id) : await widget.onMicrophone!(id);
    if (!mounted) return;
    setState(() {
      if (worked) isOutput ? _output = id : _microphone = id;
      _problem = worked
          ? null
          : isOutput
              ? 'This browser doesn’t let Ping choose the speaker. Choose it '
                  'in your computer’s or phone’s sound settings.'
              : 'Ping could not use that microphone.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final devices = _devices;
    List<rtc.MediaDeviceInfo> of(String kind) => [
          for (final d in devices ?? const <rtc.MediaDeviceInfo>[])
            if (d.kind == kind && d.deviceId.isNotEmpty) d,
        ];
    final outputs = of('audiooutput'), microphones = of('audioinput');

    Widget group(String title, List<rtc.MediaDeviceInfo> list,
        {required bool isOutput}) {
      final chosen = isOutput ? _output : _microphone;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
            child: Text(title,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.secondary)),
          ),
          Material(
            color: colors.field,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, device) in list.indexed)
                  InkWell(
                    onTap: () => _use(device.deviceId, isOutput: isOutput),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Row(
                        children: [
                          Icon(
                              isOutput
                                  ? CupertinoIcons.speaker_2_fill
                                  : CupertinoIcons.mic_fill,
                              size: 19,
                              color: colors.secondary),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                                device.label.isEmpty
                                    ? '$title ${i + 1}'
                                    : device.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 16, color: colors.text)),
                          ),
                          if (device.deviceId == chosen ||
                              (chosen == null && i == 0))
                            Icon(CupertinoIcons.checkmark_alt,
                                size: 20,
                                color: iconTint(colors),
                                semanticLabel: 'Selected'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: _volume == 0 ? 'Sound on' : 'Sound off',
                onPressed: () => _setVolume(_volume == 0 ? 1 : 0),
                icon: Icon(
                    _volume == 0
                        ? CupertinoIcons.speaker_slash_fill
                        : CupertinoIcons.speaker_3_fill,
                    color: iconTint(colors)),
              ),
              Expanded(
                child: Slider(
                  value: _volume,
                  activeColor: AppColors.accent,
                  semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                  onChanged: _setVolume,
                ),
              ),
            ],
          ),
          if (devices == null)
            const Padding(
              padding: EdgeInsets.all(20),
              child: CupertinoActivityIndicator(),
            ),
          if (outputs.isNotEmpty) group('Speaker', outputs, isOutput: true),
          if (widget.onMicrophone != null && microphones.isNotEmpty)
            group('Microphone', microphones, isOutput: false),
          if (_problem != null || (devices != null && outputs.isEmpty))
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
              child: Text(
                  _problem ??
                      'Your phone or browser chooses the speaker. Connect '
                          'headphones to switch.',
                  style: TextStyle(fontSize: 14, color: colors.secondary)),
            ),
        ],
      ),
    );
  }

  void _setVolume(double value) {
    setState(() => _volume = value);
    widget.onVolume(value);
  }
}

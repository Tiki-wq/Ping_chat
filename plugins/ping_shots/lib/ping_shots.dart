import 'package:flutter/services.dart';

const _channel = EventChannel('ping/shots');

/// One event for each screenshot, straight away. Only for iPhones and iPads.
Stream<void> screenshots() => _channel.receiveBroadcastStream().map((_) {});

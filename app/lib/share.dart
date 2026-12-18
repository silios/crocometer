// Opens the Android share sheet with some text (see MainActivity.kt). No extra package needed.
import 'package:flutter/services.dart';

const _channel = MethodChannel('gr.silios.walkpad/share');

/// [name] is the suggested file name, e.g. walkpad-sessions-2026-12-18.csv.
Future<void> shareText(String name, String text) =>
    _channel.invokeMethod('text', {'name': name, 'text': text});

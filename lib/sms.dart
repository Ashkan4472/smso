import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class Sms {
  final int id, date, type; // type: 1 inbox, 2 sent
  final String address, body;
  final bool read;

  Sms(this.id, this.address, this.body, this.date, this.type, this.read);

  factory Sms.fromJson(Map m) => Sms((m['id'] as num).toInt(), m['address'],
      m['body'], (m['date'] as num).toInt(), m['type'], m['read']);

  Map<String, Object> toJson() => {
        'id': id, 'address': address, 'body': body, //
        'date': date, 'type': type, 'read': read,
      };

  /// Stable across delete/restore (provider _id is not).
  String get key => '$address|$date';
}

/// Digits-only key for matching numbers across formats: last 10 digits, or '' if under 7.
String phoneKey(String address) {
  final d = StringBuffer();
  for (final c in address.runes) {
    if (c >= 0x30 && c <= 0x39) {
      d.writeCharCode(c);
    } else if (c >= 0x6F0 && c <= 0x6F9) {
      d.writeCharCode(c - 0x6F0 + 0x30);
    } else if (c >= 0x660 && c <= 0x669) {
      d.writeCharCode(c - 0x660 + 0x30);
    }
  }
  final s = d.toString();
  return s.length < 7 ? '' : s.substring(s.length - 10 < 0 ? 0 : s.length - 10);
}

/// Kotlin side: android/app/src/main/kotlin/dev/ashkan/smso/MainActivity.kt
class SmsApi {
  static const _ch = MethodChannel('smso');

  static Future<bool> requestRead() async =>
      await _ch.invokeMethod<bool>('requestRead') ?? false;
  static Future<bool> isDefault() async =>
      await _ch.invokeMethod<bool>('isDefault') ?? false;
  static Future<String> defaultInfo() async =>
      await _ch.invokeMethod<String>('defaultInfo') ?? '';
  static Future<bool> requestDefault() async =>
      await _ch.invokeMethod<bool>('requestDefault') ?? false;
  static Future<void> openDefaultApps() => _ch.invokeMethod('openDefaultApps');
  static Future<String> filesDir() async =>
      (await _ch.invokeMethod<String>('filesDir'))!;

  /// Contact names keyed by [phoneKey]; empty if permission is denied.
  static Future<Map<String, String>> contacts() async {
    final raw = await _ch.invokeMapMethod<String, String>('contacts') ?? {};
    final out = <String, String>{};
    raw.forEach((n, name) {
      final k = phoneKey(n);
      if (k.isNotEmpty) out[k] = name;
    });
    return out;
  }

  static Future<List<Sms>> list() async =>
      (await _ch.invokeListMethod<Map>('list'))!.map(Sms.fromJson).toList();
  static Future<int> delete(List<int> ids) async =>
      await _ch.invokeMethod<int>('delete', ids) ?? 0;
  static Future<int> restore(List<Sms> ms) async =>
      await _ch.invokeMethod<int>('restore', ms.map((m) => m.toJson()).toList()) ?? 0;
}

class Example {
  final String address, body, label; // label: 'ad' | 'keep'
  Example(this.address, this.body, this.label);
  factory Example.fromJson(Map m) => Example(m['address'], m['body'], m['label']);
  Map toJson() => {'address': address, 'body': body, 'label': label};
}

/// Labels and backups live only in the app's private files dir. They are
/// kept after deletion so the model keeps learning from deleted ads.
class Store {
  late String dir;
  Map<String, Example> labels = {};

  File get _labels => File('$dir/labels.json');

  Future<void> load() async {
    dir = await SmsApi.filesDir();
    if (await _labels.exists()) {
      final j = jsonDecode(await _labels.readAsString()) as Map;
      labels = j.map((k, v) => MapEntry(k as String, Example.fromJson(v)));
    }
  }

  Future<void> save() async {
    final tmp = File('$dir/labels.json.tmp');
    await tmp.writeAsString(jsonEncode(labels), flush: true);
    await tmp.rename(_labels.path);
  }

  Future<void> backup(List<Sms> ms) => File(
          '$dir/backup-${DateTime.now().millisecondsSinceEpoch}.json')
      .writeAsString(jsonEncode(ms), flush: true);

  Future<File?> lastBackup() async {
    final fs = Directory(dir)
        .listSync()
        .whereType<File>()
        .where((f) => RegExp(r'backup-\d+\.json$').hasMatch(f.path))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return fs.isEmpty ? null : fs.last;
  }
}

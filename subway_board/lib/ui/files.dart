// Reading and saving files through the system file picker.
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../app/store.dart';

/// Asks for a file and returns its text, or null if nothing was picked.
Future<String?> pickTextFile() async {
  final files = await FilePicker.pickFiles();
  if (files.isEmpty) return null;
  return utf8.decode(await files.first.readAsBytes(), allowMalformed: true);
}

/// Asks where to save [text] as [name], then toasts [done] (or the failure).
Future<void> saveTextFile(AppState app, String name, String text, {required String mime, required String done}) async {
  try {
    final uri = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: mime);
    if (uri != null) app.showToast(done);
  } on Exception catch (e) {
    debugPrint('saving $name failed: $e');
    app.showToast('Could not save the file');
  }
}

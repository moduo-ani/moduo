import 'package:flutter/material.dart';
import 'package:nipaplay/services/file_picker_service.dart';

/// Shared by both local media entry points. Importing is specific to media;
/// download destinations and app storage settings must still choose directories.
Future<String?> pickLocalMediaDirectory(BuildContext context) async {
  return FilePickerService().pickDirectory();
}

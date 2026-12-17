import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<String?> platformDownloadReadme(String markdown) async {
  final directory =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final file = File('${directory.path}${Platform.pathSeparator}README.md');
  await file.writeAsString(markdown);
  return file.path;
}

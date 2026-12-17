// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

Future<String?> platformDownloadReadme(String markdown) async {
  final bytes = Uint8List.fromList(markdown.codeUnits);
  final blob = html.Blob([bytes], 'text/markdown;charset=utf-8');
  final url = html.Url.createObjectUrlFromBlob(blob);
  html.AnchorElement(href: url)
    ..setAttribute('download', 'README.md')
    ..click();
  html.Url.revokeObjectUrl(url);
  return 'README.md';
}

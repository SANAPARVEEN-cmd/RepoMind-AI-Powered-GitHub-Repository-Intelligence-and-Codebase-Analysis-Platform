import 'readme_download_service_stub.dart'
    if (dart.library.io) 'readme_download_service_io.dart'
    if (dart.library.html) 'readme_download_service_web.dart';

Future<String?> downloadReadme(String markdown) =>
    platformDownloadReadme(markdown);

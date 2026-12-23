// ignore: depend_on_referenced_packages
import 'package:web/web.dart' as web;

Future<bool> openExternalUrl(String url) async {
  final parsed = Uri.tryParse(url);
  if (parsed == null || parsed.scheme != 'https') {
    return false;
  }
  web.window.open(parsed.toString(), '_blank', 'noopener,noreferrer');
  return true;
}

import 'package:web/web.dart' as web;

void openCity(String city) {
  final url = Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': city,
  });
  web.window.open(url.toString(), '_blank', 'noopener,noreferrer');
}

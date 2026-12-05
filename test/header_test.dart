import 'package:http/http.dart' as http;

void main() {
  final request = http.Request('GET', Uri.parse('http://example.com'));
  request.headers['Range'] = 'bytes=0-';
  print('Headers: ${request.headers}');
  print('Headers map: ${request.headers.toString()}');
}
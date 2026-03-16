import 'dart:convert';
import 'package:http/http.dart' as http;

void main() async {
  final url = Uri.parse('http://j14m102.p.ssafy.io/api/api/route/detail?sx=127.0396&sy=37.5012&ex=128.3305&ey=36.1284&path_index=0');
  final res = await http.get(url);
  print(res.statusCode);
  if (res.statusCode == 200) {
    print(res.body);
  } else {
    print('Failed');
  }
}

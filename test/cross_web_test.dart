// 웹(크롬)에서도 같은 결과인지 — flutter test --platform chrome test/cross_web_test.dart
import 'dart:convert';

import 'package:bibleblok_app/models/cross_puzzle.dart';
import 'package:bibleblok_app/services/pptx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('엇갈림', () {
    final b = layoutCross([CrossWord(word: '가나안'), CrossWord(word: '나그네')]);
    expect(b.letters.length, 5);
  });
  test('zip 글자 확인값(CRC32)', () {
    final z = zipStore({'a.txt': utf8.encode('hello')});
    // 'hello' 의 CRC32 = 0x3610A686 (낱파일 머리 14번째 바이트부터)
    expect(z.sublist(14, 18), [0x86, 0xA6, 0x10, 0x36]);
  });
}

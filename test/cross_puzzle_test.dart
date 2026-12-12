import 'dart:io';

import 'package:bibleblok_app/models/cross_puzzle.dart';
import 'package:bibleblok_app/services/pptx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final words = [
    '아브라함', '고향', '친척', '아버지의집', '약속', '믿음', '순종', '가나안', '제단', '여호와', '축복', '사라', '별', '모래', '하란', '나그네', '장막', '이삭',
  ].map((w) => CrossWord(word: w, clue: '$w 열쇠', point: '$w 요점')).toList();

  test('판 짜기: 겹치는 글자로 엇갈려 놓고, 설교 순서로 번호', () {
    final b = layoutCross(words);
    final buf = StringBuffer();
    for (var r = 0; r < b.rows; r++) {
      for (var c = 0; c < b.cols; c++) {
        buf.write(b.letters[(r, c)] ?? '・');
      }
      buf.writeln();
    }
    // ignore: avoid_print
    print('${b.rows}x${b.cols} 들어감 ${b.placed.length}, 빠짐 ${b.skipped.map((w) => w.word).toList()}\n$buf');
    for (final p in b.placed) {
      // ignore: avoid_print
      print('${p.number} ${p.across ? '가로' : '세로'} ${p.w.word}');
    }
    expect(b.placed.length, greaterThanOrEqualTo(8));
    expect(b.placed.length, lessThanOrEqualTo(kCrossMaxWords));
    // 번호는 목록(설교) 순서
    for (var i = 1; i < b.placed.length; i++) {
      expect(words.indexOf(b.placed[i - 1].w) < words.indexOf(b.placed[i].w), isTrue);
    }
    // 낱말마다 칸 글자가 맞다
    for (final p in b.placed) {
      for (var i = 0; i < p.length; i++) {
        expect(b.letters[p.cell(i)], p.w.letters[i]);
      }
    }
    final slides = buildSlides(b, CrossStyle(), title: '아브라함의 믿음', passage: '창 12:1-9');
    expect(slides.length, 1 + b.placed.length * 2 + 1);
  });
  test('파워포인트 파일: zip 머리·슬라이드 수', () {
    final b = layoutCross(words);
    final st = CrossStyle(font: Platform.environment['CROSS_FONT'] ?? '맑은 고딕');
    final slides = buildSlides(b, st, title: '아브라함의 믿음', passage: '창 12:1-9');
    final only = int.tryParse(Platform.environment['CROSS_SLIDE'] ?? '');
    final bytes = buildPptx(only == null ? slides : [slides[only]], st, title: '아브라함의 믿음');
    expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
    final out = Platform.environment['CROSS_PPTX_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });

  test('같은 글자를 함께 쓰는 낱말은 엇갈려 이어진 판 하나로', () {
    final b = layoutCross([CrossWord(word: '아브라함'), CrossWord(word: '아버지'), CrossWord(word: '사라')]);
    expect(b.letters.length, 4 + 3 + 2 - 2); // 아·라 두 칸을 함께 쓴다
    expect(b.placed.where((p) => !p.across).length, 2);
  });
}

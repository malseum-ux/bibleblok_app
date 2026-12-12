import 'dart:io';

import 'package:bibleblok_app/models/cross_puzzle.dart';
import 'package:bibleblok_app/services/pptx_writer.dart';
import 'package:flutter_test/flutter_test.dart';

/// 판의 글자 칸이 모두 하나로 이어져 있는가
bool connected(CrossBoard b) {
  if (b.letters.isEmpty) return true;
  final seen = <(int, int)>{};
  final stack = [b.letters.keys.first];
  while (stack.isNotEmpty) {
    final (r, c) = stack.removeLast();
    if (!seen.add((r, c))) continue;
    for (final n in [(r - 1, c), (r + 1, c), (r, c - 1), (r, c + 1)]) {
      if (b.letters.containsKey(n) && !seen.contains(n)) stack.add(n);
    }
  }
  return seen.length == b.letters.length;
}

String draw(CrossBoard b) {
  final buf = StringBuffer();
  for (var r = 0; r < b.rows; r++) {
    for (var c = 0; c < b.cols; c++) {
      buf.write(b.letters[(r, c)] ?? '・');
    }
    buf.writeln();
  }
  return buf.toString();
}

// 중심 낱말 6개 + 잇는 낱말 후보 (AI 에게 "판의 글자 + 이어야 할 글자" 로 받는 모양)
final cores = ['고향', '약속', '축복', '제단', '순종', '가나안'];
final bridges = ['향약', '속축', '복제', '단순', '종가', '고난', '안식', '기도', '장막', '복음', '약속의땅', '나라'];
List<CrossWord> sample() => [
      for (final w in cores) CrossWord(word: w, clue: '$w 열쇠', point: '$w 요점'),
      for (final w in bridges) CrossWord(word: w, clue: '$w 열쇠', point: '', core: false),
    ];

void main() {
  test('하나로 이어진 판: 중심 낱말을 잇는 낱말로 이어, 10~15개', () {
    final words = sample();
    final b = layoutCross(words);
    // ignore: avoid_print
    print('${b.rows}x${b.cols} ${b.placed.length}개 (중심 ${b.placed.where((p) => p.w.core).length})\n${draw(b)}');
    expect(connected(b), isTrue);
    expect(b.placed.where((p) => p.w.core).length, cores.length);
    expect(b.placed.length, inInclusiveRange(kCrossMinWords, kCrossMaxWords));
    // 번호는 목록 순서
    for (var i = 1; i < b.placed.length; i++) {
      expect(words.indexOf(b.placed[i - 1].w) < words.indexOf(b.placed[i].w), isTrue);
    }
    for (final p in b.placed) {
      for (var i = 0; i < p.length; i++) {
        expect(b.letters[p.cell(i)], p.w.letters[i]);
      }
    }
    final slides = buildSlides(b, CrossStyle(), title: '아브라함의 믿음', passage: '창 12:1-9');
    expect(slides.length, 1 + b.placed.length * 2 + 1);
  });

  test('이을 길이 없는 중심 낱말은 따로 놓지 않고 못 들어감으로', () {
    final b = layoutCross([CrossWord(word: '아브라함'), CrossWord(word: '사라'), CrossWord(word: '모세')]);
    expect(connected(b), isTrue);
    expect(b.skipped.map((w) => w.word), ['모세']);
    final (grid, missing) = crossNeeds(b, [CrossWord(word: '아브라함'), ...b.skipped]);
    expect(grid, isNotEmpty);
    expect(b.skipped.single.core, isTrue);
    expect(missing, ['모', '세']);
  });

  test('같은 글자를 함께 쓰는 낱말은 엇갈려 이어진 판 하나로', () {
    final b = layoutCross([CrossWord(word: '아브라함'), CrossWord(word: '아버지'), CrossWord(word: '사라')]);
    expect(b.letters.length, 4 + 3 + 2 - 2); // 아·라 두 칸을 함께 쓴다
    expect(b.placed.where((p) => !p.across).length, 2);
  });

  test('파워포인트 파일: zip 머리', () {
    final b = layoutCross(sample());
    final st = CrossStyle(font: Platform.environment['CROSS_FONT'] ?? '맑은 고딕');
    final slides = buildSlides(b, st, title: '아브라함의 믿음', passage: '창 12:1-9');
    final only = int.tryParse(Platform.environment['CROSS_SLIDE'] ?? '');
    final bytes = buildPptx(only == null ? slides : [slides[only]], st, title: '아브라함의 믿음');
    expect(bytes.sublist(0, 4), [0x50, 0x4b, 0x03, 0x04]);
    final out = Platform.environment['CROSS_PPTX_OUT'];
    if (out != null) File(out).writeAsBytesSync(bytes);
  });

  test('글자 짝: 판의 글자|못 들어간 낱말 글자, 그 짝의 낱말로 잇는다 (감람산 → 재산 → 재림)', () {
    final words = [CrossWord(word: '감람산'), CrossWord(word: '재림')];
    final b = layoutCross(words);
    expect(b.skipped.length, 1);
    final pairs = crossPairs(b, words);
    // 판에 놓인 낱말의 글자가 앞, 못 들어간 낱말의 글자가 뒤
    expect(pairs, anyOf(containsAll(['산|재', '감|림']), containsAll(['재|산', '림|감'])));
    // AI 가 '산|재' 짝으로 '재산'을 주면
    final b2 = layoutCross([...words, CrossWord(word: '재산', core: false)]);
    expect(b2.skipped, isEmpty);
    expect(connected(b2), isTrue);
  });
}

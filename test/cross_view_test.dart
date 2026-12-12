// 십자말풀이 탭 — 낱말 받기·판·설교 파일 저장
import 'package:bibleblok_app/models/cross_puzzle.dart';
import 'package:bibleblok_app/models/item.dart';
import 'package:bibleblok_app/theme/app_colors.dart';
import 'package:bibleblok_app/widgets/cross_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AI 글에서 낱말 읽기 — 앞뒤 군말·코드 울타리·중복·띄어쓰기', () {
    const text = '여기 있습니다\n```json\n{"words":[{"word":"아브라함","clue":"믿음의 조상","point":"떠남"},{"word":"아브 라함","clue":"x"},{"word":"약속","clue":"별","point":"붙듦"}]}\n```';
    final ws = parseCrossWords(text);
    expect(ws.map((w) => w.word), ['아브라함', '약속']);
    expect(ws.first.clue, '믿음의 조상');
    expect(parseCrossWords('없음'), isEmpty);
    // 잇는 낱말·단락 번호
    final link = parseCrossWords('{"words":[{"word":"향약","clue":"c","point":"p","para":"3"}]}', core: false).single;
    expect(link.core, isFalse);
    expect(link.para, 3);
  });

  test('설교 파일에 십자말풀이가 저장되고 다시 읽힌다', () {
    final pz = CrossPuzzle([CrossWord(word: '아브라함', clue: 'c', point: 'p'), CrossWord(word: '사라', on: false)], CrossStyle(bg: '000000', showBoard: false));
    final item = Item(id: 'a', tab: 'sermon', createdAt: 0, cross: pz.toJson());
    final back = Item.fromJson(item.toJson(), folder: '', fileName: 'a.json');
    final pz2 = CrossPuzzle.fromJson(back.cross);
    expect(pz2.words.map((w) => w.word), ['아브라함', '사라']);
    expect(pz2.words[1].on, isFalse);
    expect(pz2.style.bg, '000000');
    expect(pz2.style.showBoard, isFalse);
  });

  testWidgets('탭: 낱말 목록·판·끈 낱말은 빠짐·미리 보기 엔터로 넘김', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pz = CrossPuzzle([
      CrossWord(word: '아브라함', clue: '믿음의 조상', point: '갈 바를 알지 못하고'),
      CrossWord(word: '아버지', clue: '집', point: '떠남'),
      CrossWord(word: '사라', clue: '아내', point: '약속'),
    ], CrossStyle());
    var saved = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: CrossView(puzzle: pz, lang: 'ko', bible: '개역개정성경', title: '제목', passage: '창 12:1', draftText: () => '', onChanged: () => saved++),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cross-board')), findsOneWidget);
    expect(find.textContaining('3개 들어감'), findsOneWidget);
    expect(find.text('가로 1'), findsOneWidget);
    // 하나 끄면 판에서 빠진다
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('2개 들어감'), findsOneWidget);
    expect(pz.words.last.on, isFalse);
    expect(saved, greaterThan(0));
    // 원고가 비면 안내
    await tester.tap(find.byKey(const ValueKey('cross-ai')));
    await tester.pumpAndSettle();
    expect(find.text('설교문작성 탭에 원고를 먼저 써 주세요.'), findsOneWidget);
    // 슬라이드 미리 보기: 표지 → 엔터 → 1번 열쇠 → 엔터 → 1번 요점
    await tester.tap(find.byKey(const ValueKey('cross-preview')));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / 6'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('믿음의 조상'), findsNWidgets(2)); // 목록 칸 + 슬라이드
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('갈 바를 알지 못하고'), findsWidgets);
  });
}

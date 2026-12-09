// 설교 설계도 — 자료 모양, 개요, 오른쪽 창 [설계도] 탭
import 'package:bibleblok_app/models/item.dart';
import 'package:bibleblok_app/providers/app_state.dart';
import 'package:bibleblok_app/screens/step_view.dart';
import 'package:bibleblok_app/services/store.dart';
import 'package:bibleblok_app/theme/app_colors.dart';
import 'package:bibleblok_app/widgets/sermon_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'memory_fs.dart';

Future<(Store, Item)> _setup(WidgetTester tester) async {
  final store = Store(MemoryFs());
  await store.loadAll();
  final item = await store.createItem('sermon', {'date': '2026-11-22', 'title': '인간 욕망의 잔인함', 'passage': '삼하 13:1-22'}, '');
  await store.saveStep(item, 0, '다윗 가정의 비극. 암논의 욕망이 시작이다.');
  final folder = FolderState()
    ..store = store
    ..status = FolderStatus.ready;
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [folderProvider.overrideWith((ref) => folder)],
    child: MaterialApp(
      theme: buildTheme(Brightness.light),
      localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
      home: Scaffold(
        body: StepView(item: item, lang: 'ko', bible: '개역개정성경', fontSize: 14, onFontSizeChange: (_) {}, isMobile: false, onGoToCell: (_) {}),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return (store, item);
}

void main() {
  test('처음 모양·번호·개요·저장 되읽기', () {
    final m = SermonMap.initial();
    expect(m.branches.map((b) => b.kind).toList(), ['bigidea', 'intro', 'body', 'body', 'body', 'conclusion', 'study']);
    final intro = m.branches[1], body2 = m.branches[3], concl = m.branches[5];
    expect(m.numberOf(intro), 1);
    expect(m.nameOf(body2, true), '본론 2');
    expect(m.numberOf(concl), 5);
    m.branches[0].thesis = '욕망은 사람을 잔인하게 만든다';
    intro.thesis = '다윗 가정의 비극';
    intro.cards.add(MapCard.fromText('다윗 가정의 비극. 암논의 욕망이 시작이다.', '1단계 서사적 해설'));
    intro.cards.first.children.add(MapCard(title: '욕망의 정의', source: '직접'));
    final o = m.outline(true);
    expect(o, contains('주제: 욕망은 사람을 잔인하게 만든다'));
    expect(o, contains('1. 서론 — 다윗 가정의 비극'));
    expect(o, contains('1.1 다윗 가정의 비극. [1단계 서사적 해설]'));
    expect(o, contains('1.1.1 욕망의 정의 [직접]'));
    // 카드 옮기기
    final card = m.removeCard(intro.cards.first.id)!;
    body2.cards.add(card);
    expect(m.outline(true), contains('3.1 다윗 가정의 비극.'));
    // 저장 → 되읽기
    final again = SermonMap.fromJson(m.toJson());
    expect(again.outline(true), m.outline(true));
  });

  test('카드 제목은 첫 문장 앞부분', () {
    expect(shortTitle('다윗 가정의 비극. 그다음 이야기'), '다윗 가정의 비극.');
    expect(shortTitle('아주 아주 긴 첫 문장이라서 스물네 글자를 훌쩍 넘어가는 문장입니다').endsWith('…'), isTrue);
  });

  testWidgets('오른쪽 창 [설계도] 탭: 단계 글을 넣으면 카드가 생기고 설교 파일에 저장된다', (tester) async {
    SharedPreferences.setMockInitialValues({'bibleblok-map-layout': 'right'});
    final (store, item) = await _setup(tester);
    await tester.tap(find.byKey(const ValueKey('right-tab-map')));
    await tester.pumpAndSettle();
    expect(find.byType(SermonMapView), findsOneWidget);
    expect(find.text('인간 욕망의 잔인함'), findsOneWidget); // 가운데
    expect(find.textContaining('서론'), findsWidgets);
    final state = tester.state(find.byType(StepView)) as dynamic;
    final introId = (state.sermonMap as SermonMap).branches.firstWhere((b) => b.kind == 'intro').id;
    state.addToMap(introId, '다윗 가정의 비극. 암논의 욕망이 시작이다.');
    await tester.pump(const Duration(milliseconds: 600)); // 저장 기다리기
    await tester.pumpAndSettle();
    expect(find.textContaining('다윗 가정의 비극.'), findsWidgets);
    expect(find.textContaining('1단계 서사적 해설'), findsWidgets);
    expect(item.map, isNotNull);
    final saved = SermonMap.fromJson(item.map);
    expect(saved.branches.firstWhere((b) => b.kind == 'intro').cards.single.source, '1단계 서사적 해설');
    // 메모판 — 같은 카드가 한 줄로
    await tester.tap(find.text('메모판'));
    await tester.pumpAndSettle();
    expect(find.text('다윗 가정의 비극.'), findsOneWidget);
    // 개요로 붙이기 → 초안 탭으로 가서 초안 끝에 들어간다
    await tester.tap(find.text('설교문 개요로 붙이기'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(item.draft, contains('1. 서론'));
    expect(find.byType(SermonMapView), findsNothing);
    expect(store.items['sermon']!.single.map, isNotNull);
    // 설교문작성 탭에서 마인드맵 함께 보기 — 왼쪽 마인드맵, 오른쪽 설교문
    expect(find.text('설교문작성'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('draft-map-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(SermonMapView), findsOneWidget);
    expect(find.byKey(const ValueKey('draft-view')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('draft-map-toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(SermonMapView), findsNothing);
  });

  Future<SermonMap> pumpMap(WidgetTester tester, {String layout = 'right'}) async {
    SharedPreferences.setMockInitialValues({'bibleblok-map-layout': layout});
    final m = SermonMap.initial();
    final intro = m.branches[1];
    intro.cards.addAll([MapCard(title: '첫째 카드', source: '직접'), MapCard(title: '둘째 카드', source: '직접')]);
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: SermonMapView(map: m, lang: 'ko', title: '제목', passage: '삼하 13:1-22', onChanged: (_) {}, onPasteOutline: () {}, onAiWrite: (_, _) {}),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('마인드맵'));
    await tester.pumpAndSettle();
    return m;
  }

  Future<void> dragTo(WidgetTester tester, Finder from, Offset to) async {
    final g = await tester.startGesture(tester.getCenter(from));
    await tester.pump(const Duration(milliseconds: 50));
    await g.moveBy(const Offset(0, 20));
    await tester.pump();
    await g.moveTo(to);
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('카드 위에 놓으면 하위 가지, 카드 사이에 놓으면 그 자리', (tester) async {
    final m = await pumpMap(tester);
    final intro = m.branches[1];
    final a = intro.cards[0], b = intro.cards[1];
    // 둘째 카드를 첫째 카드 위에 → 하위 가지
    await dragTo(tester, find.byKey(ValueKey('map-card-${b.id}')), tester.getCenter(find.byKey(ValueKey('map-card-${a.id}'))));
    expect(intro.cards.map((c) => c.title).toList(), ['첫째 카드']);
    expect(a.children.single.title, '둘째 카드');
    expect(find.textContaining('1.1.1 둘째 카드'), findsOneWidget);
    // 하위 가지를 다시 첫째 카드 앞 사이로 → 같은 줄 맨 앞
    await dragTo(tester, find.byKey(ValueKey('map-card-${b.id}')), tester.getCenter(find.byKey(ValueKey('map-gap-${identityHashCode(intro.cards)}-0'))));
    expect(intro.cards.map((c) => c.title).toList(), ['둘째 카드', '첫째 카드']);
    expect(a.children, isEmpty);
    // 양쪽 배치는 없다
    expect(find.byKey(const ValueKey('map-layout-both')), findsNothing);
  });

  testWidgets('배치 고르기: 오른쪽으로 바꾸면 기억한다 (예전 양쪽은 나무로)', (tester) async {
    await pumpMap(tester, layout: 'both');
    expect(find.text('설교 정보'), findsNothing); // 나무로 열림
    await tester.tap(find.byKey(const ValueKey('map-layout-right')));
    await tester.pumpAndSettle();
    final info = tester.getTopLeft(find.text('설교 정보')).dx;
    final km = tester.getTopLeft(find.textContaining('추가 공부 주제')).dx;
    expect((km - info).abs() < 2, isTrue); // 오른쪽: 이름표가 모두 같은 줄(왼쪽 끝)에 위→아래
    expect(tester.getTopLeft(find.textContaining('추가 공부 주제')).dy > tester.getTopLeft(find.text('설교 정보')).dy, isTrue);
    expect((await SharedPreferences.getInstance()).getString('bibleblok-map-layout'), 'right');
    await tester.tap(find.byKey(const ValueKey('map-fit')));
    await tester.pumpAndSettle();
  });

  testWidgets('가지 메뉴 붙여넣기: 복사한 글이 카드로 들어간다', (tester) async {
    final m = await pumpMap(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': '복사한 글입니다. 둘째 문장'};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final concl = m.branches.firstWhere((b) => b.kind == 'conclusion');
    await tester.tap(find.descendant(of: find.byKey(ValueKey('map-branch-menu-${concl.id}')), matching: find.byType(Icon)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('붙여넣기').last);
    await tester.pumpAndSettle();
    expect(concl.cards.single.title, '복사한 글입니다.');
    expect(concl.cards.single.source, '붙여넣기');
  });

  _memoTests();
}

// ── 메모판(개요)·나무 그림 ──

Future<SermonMap> _pumpMemo(WidgetTester tester, {String view = 'memo'}) async {
  SharedPreferences.setMockInitialValues({'bibleblok-map-layout': 'tree'});
  final m = SermonMap.initial();
  tester.view.physicalSize = const Size(1400, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: Scaffold(
      body: SermonMapView(map: m, lang: 'ko', title: '야곱의 사랑', passage: '창 29:1-20', onChanged: (_) {}, onPasteOutline: () {}, onAiWrite: (_, _) {}),
    ),
  ));
  await tester.pumpAndSettle();
  if (view == 'memo') {
    await tester.tap(find.text('메모판'));
    await tester.pumpAndSettle();
  }
  return m;
}

Future<void> _menu(WidgetTester tester, String id, String item) async {
  await tester.tap(find.byKey(ValueKey('memo-menu-$id')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

Future<void> _dragLine(WidgetTester tester, String fromId, String toId, Offset at) async {
  final target = find.byKey(ValueKey('memo-line-$toId'));
  final row = find.ancestor(of: target, matching: find.byType(DragTarget<Object>)).first;
  final g = await tester.startGesture(tester.getCenter(find.byKey(ValueKey('memo-handle-$fromId'))));
  await tester.pump();
  await g.moveBy(const Offset(0, 8));
  await tester.pump();
  await g.moveTo(tester.getTopLeft(row) + at);
  await tester.pump();
  await g.up();
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  final f = FocusManager.instance.primaryFocus!;
  final field = find.byWidgetPredicate((w) => w is EditableText && w.focusNode == f);
  await tester.enterText(field, text);
  await tester.pump();
}

void _memoTests() {
  testWidgets('메모판 ⋮⋮ 끌어 옮기기: 위쪽=그 위, 아래쪽=그 아래, 오른쪽으로 더=하위 줄', (tester) async {
    final m = await _pumpMemo(tester);
    final intro = m.branches.firstWhere((b) => b.kind == 'intro');
    final a = MapCard(title: '가'), b = MapCard(title: '나'), c = MapCard(title: '다');
    intro.cards.addAll([a, b, c]);
    await tester.tap(find.text('마인드맵'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('메모판'));
    await tester.pumpAndSettle();
    // 다 → 가 의 위쪽
    await _dragLine(tester, c.id, a.id, const Offset(120, 4));
    expect(intro.cards.map((x) => x.title).toList(), ['다', '가', '나']);
    // 다 → 나 의 아래쪽(왼편)
    await _dragLine(tester, c.id, b.id, const Offset(60, 28));
    expect(intro.cards.map((x) => x.title).toList(), ['가', '나', '다']);
    // 다 → 가 의 아래쪽, 오른쪽으로 더 → 가 의 하위 줄
    await _dragLine(tester, c.id, a.id, const Offset(300, 28));
    expect(intro.cards.map((x) => x.title).toList(), ['가', '나']);
    expect(a.children.single.title, '다');
  });

  testWidgets('메모판 보기 단추: 1단계·2단계·모두 접기·모두 펴기', (tester) async {
    final m = await _pumpMemo(tester);
    final intro = m.branches.firstWhere((b) => b.kind == 'intro');
    final top = MapCard(title: '윗줄', children: [MapCard(title: '아랫줄')]);
    intro.cards.add(top);
    await tester.tap(find.byKey(const ValueKey('memo-level-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('memo-line-${top.id}')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('memo-level-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('memo-line-${top.id}')), findsOneWidget);
    expect(find.byKey(ValueKey('memo-line-${top.children.first.id}')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('memo-unfold-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('memo-line-${top.children.first.id}')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('memo-fold-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('memo-line-${top.id}')), findsNothing);
    expect(find.byKey(const ValueKey('memo-act-new')), findsNothing); // 떠 있던 아이콘 줄은 없다
  });

  testWidgets('마인드맵: 제목 아래 상자에 주제·부제, 별표 없음', (tester) async {
    for (final layout in ['tree', 'right']) {
      SharedPreferences.setMockInitialValues({'bibleblok-map-layout': layout});
      final m = SermonMap.initial();
      final theme = m.branches.firstWhere((b) => b.kind == 'bigidea');
      theme.thesis = '아브라함 이야기';
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(layout),
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: SermonMapView(map: m, lang: 'ko', title: '설교 제목', onChanged: (_) {}, onPasteOutline: () {}, onAiWrite: (_, _) {})),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('마인드맵'));
      await tester.pumpAndSettle();
      // 주제 한 문장은 제목 아래 상자 안
      final root = find.byKey(const ValueKey('map-root'));
      expect(find.descendant(of: root, matching: find.text('아브라함 이야기')), findsOneWidget, reason: layout);
      expect(find.textContaining('★'), findsNothing, reason: layout);
      expect(find.textContaining('Big Idea'), findsNothing, reason: layout);
      // 부제가 생기면 같은 상자에 나온다
      theme.cards.add(MapCard(title: '믿음의 조상'));
      await tester.tap(find.text('메모판'));
      await tester.pumpAndSettle();
      expect(find.text('부제'), findsWidgets, reason: layout);
      await tester.tap(find.text('마인드맵'));
      await tester.pumpAndSettle();
      expect(find.textContaining('믿음의 조상'), findsOneWidget, reason: layout);
      expect(find.descendant(of: find.byKey(const ValueKey('map-root')), matching: find.textContaining('믿음의 조상')), findsOneWidget, reason: layout);
    }
  });

  testWidgets('메모판에서 본론 빼기: 빈 본론은 ⌫, 찬 본론은 [지우기] 뒤 확인, 서론은 안 빠짐', (tester) async {
    final m = await _pumpMemo(tester);
    final bodies = m.ordered.where((b) => b.kind == 'body').toList();
    expect(bodies.length, 3);
    // 빈 본론 3 줄에서 ⌫ → 빠진다
    await tester.tap(find.byKey(ValueKey('memo-line-${bodies[2].id}')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(m.ordered.where((b) => b.kind == 'body').length, 2);
    // 줄이 있는 본론 1: ⌫로는 안 빠지고, [지우기]는 확인 뒤 빠진다
    bodies[0].cards.add(MapCard(title: '안의 줄'));
    await tester.tap(find.byKey(ValueKey('memo-line-${bodies[0].id}')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(m.branches.contains(bodies[0]), isTrue);
    await _menu(tester, bodies[0].id, '이 본론 빼기');
    await tester.tap(find.text('빼기'));
    await tester.pumpAndSettle();
    expect(m.branches.contains(bodies[0]), isFalse);
    expect(m.ordered.where((b) => b.kind == 'body').length, 1);
    // 서론 줄 메뉴에는 빼기가 없다
    final intro = m.branches.firstWhere((b) => b.kind == 'intro');
    await tester.tap(find.byKey(ValueKey('memo-menu-${intro.id}')));
    await tester.pumpAndSettle();
    expect(find.text('이 본론 빼기'), findsNothing);
    expect(find.text('하위 줄 넣기'), findsOneWidget);
  });

  testWidgets('메모판: Enter 새 줄 · Tab 한 층 아래 · Shift+Tab 한 층 위 · 빈 줄 ⌫ 지우기', (tester) async {
    final m = await _pumpMemo(tester);
    final intro = m.branches.firstWhere((b) => b.kind == 'intro');
    // 서론 줄에서 Enter → 서론 첫 줄
    await tester.tap(find.byKey(ValueKey('memo-line-${intro.id}')));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await _type(tester, '우리는 서로 사랑합시다');
    expect(intro.cards.single.title, '우리는 서로 사랑합시다');
    // Enter → 같은 층 새 줄
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await _type(tester, '그래도 사랑합시다');
    expect(intro.cards.map((c) => c.title).toList(), ['우리는 서로 사랑합시다', '그래도 사랑합시다']);
    // Tab → 앞 줄의 하위로
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(intro.cards.length, 1);
    expect(intro.cards.first.children.single.title, '그래도 사랑합시다');
    // Shift+Tab → 다시 위층으로
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle();
    expect(intro.cards.length, 2);
    // 빈 줄을 만들고 ⌫ → 지워진다
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(intro.cards.length, 3);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.pumpAndSettle();
    expect(intro.cards.length, 2);
    // 줄 ⋯ 메뉴: 하위 줄 넣기
    await _menu(tester, intro.cards[1].id, '하위 줄 넣기');
    await _type(tester, '너무나 소중합니다');
    expect(intro.cards[1].children.single.title, '너무나 소중합니다');
    // 개요에도 그대로
    expect(m.outline(true), contains('1.2.1 너무나 소중합니다'));
  });

  testWidgets('메모판 줄 위로·아래로: 가지 끝이면 옆 가지로, 접기', (tester) async {
    final m = await _pumpMemo(tester);
    final intro = m.branches.firstWhere((b) => b.kind == 'intro');
    final body1 = m.ordered.firstWhere((b) => b.kind == 'body');
    intro.cards.add(MapCard(title: '첫째'));
    intro.cards.first.children.add(MapCard(title: '첫째 아래'));
    // 다시 그리기
    await tester.tap(find.text('마인드맵'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('메모판'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('memo-line-${intro.cards.first.id}')));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.alt);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.alt);
    await tester.pumpAndSettle();
    expect(intro.cards, isEmpty);
    expect(body1.cards.first.title, '첫째');
    // 접기 → 아래 줄이 안 보인다
    expect(find.byKey(ValueKey('memo-line-${body1.cards.first.children.first.id}')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('memo-fold-${body1.cards.first.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(ValueKey('memo-line-${body1.cards.first.children.first.id}')), findsNothing);
  });

  testWidgets('나무 그림: 메모판 내용이 가지로, 동그라미로 접기, 배율 표시', (tester) async {
    SharedPreferences.setMockInitialValues({'bibleblok-map-layout': 'tree'});
    final m = SermonMap.initial();
    final body1 = m.ordered.firstWhere((b) => b.kind == 'body');
    final love = MapCard(title: '우리들의 사랑은', children: [MapCard(title: '너무나 소중합니다'), MapCard(title: '정말 사랑합시다')]);
    body1.cards.addAll([MapCard(title: '야곱이 어찌어찌해서'), love]);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SermonMapView(map: m, lang: 'ko', title: '야곱의 사랑', onChanged: (_) {}, onPasteOutline: () {}, onAiWrite: (_, _) {})),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('마인드맵'));
    await tester.pumpAndSettle();
    expect(find.text('야곱의 사랑'), findsOneWidget);
    expect(find.text('너무나 소중합니다'), findsOneWidget);
    expect(find.textContaining('%'), findsOneWidget);
    // 하위 가지는 윗가지보다 오른쪽
    expect(tester.getTopLeft(find.text('너무나 소중합니다')).dx > tester.getTopLeft(find.text('우리들의 사랑은')).dx, isTrue);
    await tester.tap(find.byKey(ValueKey('map-fold-${love.id}')));
    await tester.pumpAndSettle();
    expect(find.text('너무나 소중합니다'), findsNothing);
  });
}

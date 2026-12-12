// 설교 십자말풀이 — 낱말(설교 순서대로) · 판 짜기 · 슬라이드 모양
//
// 설교 파일 안 "cross": {
//   "words": [{ "word": "아브라함", "clue": "…", "point": "…", "on": true }],
//   "style": { … CrossStyle … }
// }
import 'dart:math' as math;


/// 낱말 하나 — 목록 순서가 곧 설교 순서(번호 순서)
class CrossWord {
  String word;
  String clue;
  String point;
  bool on;

  /// 중심 낱말(원고에서 고른 낱말) — 아니면 판을 잇는 낱말
  bool core;

  /// 관련된 원고 단락 번호 (1부터, 모르면 0) — 목록 순서를 정할 때 쓴다
  int para;

  CrossWord({this.word = '', this.clue = '', this.point = '', this.on = true, this.core = true, this.para = 0});

  /// 칸에 들어갈 글자들 (띄어쓰기·문장부호 없이)
  List<String> get letters => [for (final r in cleanWord(word).runes) String.fromCharCode(r)];

  static String cleanWord(String w) => w.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');

  factory CrossWord.fromJson(Map j) => CrossWord(
        word: '${j['word'] ?? ''}',
        clue: '${j['clue'] ?? ''}',
        point: '${j['point'] ?? ''}',
        on: j['on'] != false,
        core: j['core'] != false,
        para: j['para'] is num ? (j['para'] as num).toInt() : 0,
      );

  Map<String, dynamic> toJson() => {
        'word': word,
        'clue': clue,
        'point': point,
        if (!on) 'on': false,
        if (!core) 'core': false,
        if (para > 0) 'para': para,
      };
}

/// 판에 놓인 낱말
class Placed {
  final CrossWord w;
  final int row;
  final int col;
  final bool across;

  /// 설교 순서 번호 (1부터)
  int number = 0;

  Placed(this.w, this.row, this.col, this.across);

  int get length => w.letters.length;
  (int, int) cell(int i) => across ? (row, col + i) : (row + i, col);
  Iterable<(int, int)> get cells sync* {
    for (var i = 0; i < length; i++) {
      yield cell(i);
    }
  }
}

/// 짜 놓은 판 — 칸 좌표는 0부터 (rows × cols 안)
class CrossBoard {
  final int rows;
  final int cols;
  final Map<(int, int), String> letters;

  /// 설교 순서대로
  final List<Placed> placed;

  /// 판에 못 들어간 낱말 (켜져 있으나 겹치는 글자가 없거나 자리가 없음)
  final List<CrossWord> skipped;

  CrossBoard(this.rows, this.cols, this.letters, this.placed, this.skipped);

  bool get isEmpty => placed.isEmpty;

  /// 이 칸에서 시작하는 낱말 번호들 ("1", "3·5")
  String? numberAt((int, int) c) {
    final ns = [for (final p in placed) if (p.cell(0) == c) p.number];
    if (ns.isEmpty) return null;
    ns.sort();
    return ns.join('·');
  }
}

/// 한 판에 넣는 낱말 수
const int kCrossMaxWords = 15;
const int kCrossMinWords = 10;

/// 낱말 목록 → 하나로 이어진 판 (따로 떨어진 조각 없음).
/// 중심 낱말(core)은 되도록 모두 넣고, 잇는 낱말은 중심 낱말을 잇는 데 필요한 만큼,
/// 그리고 판이 [minWords]개가 될 때까지만 쓴다. 번호는 목록 순서(설교 순서).
CrossBoard layoutCross(List<CrossWord> all, {int maxWords = kCrossMaxWords, int minWords = kCrossMinWords}) {
  final seen = <String>{};
  final ok = [for (final w in all) if (w.on && w.letters.length >= 2 && seen.add(CrossWord.cleanWord(w.word))) w];
  final cores = [for (final w in ok) if (w.core) w];
  final pool = [for (final w in ok) if (!w.core) w];
  if (ok.isEmpty) return CrossBoard(0, 0, {}, [], [for (final w in all) if (w.on) w]);

  // 시작 낱말과 자리 고르기를 여러 가지로 바꿔 가며 짜 보고 가장 좋은 판
  final starts = (cores.isNotEmpty ? cores : pool).take(8).toList();
  _Try? best;
  final rnd = math.Random(11);
  final sw = Stopwatch()..start();
  for (var round = 0; round < 12; round++) {
    for (final s in starts) {
      final t = _grow(s, cores, pool, maxWords, minWords, round == 0 ? null : rnd);
      if (best == null || t.betterThan(best)) best = t;
    }
    // 중심 낱말이 다 들어갔고 충분하거나, 오래 걸리면 그만
    if ((best!.cores == cores.length && best.placed.length >= math.min(minWords, ok.length)) || sw.elapsedMilliseconds > 700) break;
  }
  final b = best!;

  // 좌표를 0부터로 옮기고, 목록(설교) 순서로 번호
  var minR = 1000000000, minC = 1000000000, maxR = -1000000000, maxC = -1000000000;
  for (final (r, c) in b.grid.keys) {
    minR = math.min(minR, r);
    minC = math.min(minC, c);
    maxR = math.max(maxR, r);
    maxC = math.max(maxC, c);
  }
  final placed = [for (final p in b.placed) Placed(p.w, p.row - minR, p.col - minC, p.across)];
  placed.sort((x, y) => all.indexOf(x.w).compareTo(all.indexOf(y.w)));
  for (var i = 0; i < placed.length; i++) {
    placed[i].number = i + 1;
  }
  final letters = {for (final e in b.grid.entries) (e.key.$1 - minR, e.key.$2 - minC): e.value};
  final inBoard = {for (final p in placed) p.w};
  return CrossBoard(maxR - minR + 1, maxC - minC + 1, letters, placed, [for (final w in all) if (w.on && !inBoard.contains(w)) w]);
}

class _Try {
  final Map<(int, int), String> grid = {};
  final Map<(int, int), Set<bool>> dirs = {};
  final List<Placed> placed = [];

  /// 엇갈린(함께 쓰는) 칸 수
  int crossings = 0;

  int get cores => placed.where((p) => p.w.core).length;

  _Try copy() {
    final t = _Try();
    t.grid.addAll(grid);
    for (final e in dirs.entries) {
      t.dirs[e.key] = {...e.value};
    }
    t.placed.addAll(placed);
    t.crossings = crossings;
    return t;
  }

  int get area => areaWith(const []);

  /// 이 칸들을 더 놓았을 때의 판 크기 점수 (판은 그대로 둔다)
  int areaWith(Iterable<(int, int)> extra) {
    if (grid.isEmpty && extra.isEmpty) return 0;
    var minR = 1000000000, minC = 1000000000, maxR = -1000000000, maxC = -1000000000;
    for (final (r, c) in grid.keys.followedBy(extra)) {
      if (r < minR) minR = r;
      if (r > maxR) maxR = r;
      if (c < minC) minC = c;
      if (c > maxC) maxC = c;
    }
    final h = maxR - minR + 1;
    final w = maxC - minC + 1;
    // 슬라이드의 판 자리는 가로:세로 약 2.4:1 — 그 자리에 칸이 가장 크게 들어가는 판이 좋다
    final side = math.max(w.toDouble(), h * 2.4);
    return (side * side).round() * 4 + w * h;
  }

  /// 중심 낱말을 많이 → 낱말 수가 많이 → 엇갈림이 많이 → 판이 작게
  bool betterThan(_Try o) {
    if (cores != o.cores) return cores > o.cores;
    if (placed.length != o.placed.length) return placed.length > o.placed.length;
    if (crossings != o.crossings) return crossings > o.crossings;
    return area < o.area;
  }

  void put(Placed p) {
    for (var i = 0; i < p.length; i++) {
      final c = p.cell(i);
      if (grid.containsKey(c)) crossings++;
      grid[c] = p.w.letters[i];
      (dirs[c] ??= {}).add(p.across);
    }
    placed.add(p);
  }

  /// 놓을 수 있으면 겹치는 칸 수, 못 놓으면 -1
  int fits(CrossWord w, int row, int col, bool across) {
    final ls = w.letters;
    final dr = across ? 0 : 1, dc = across ? 1 : 0;
    // 앞뒤 칸은 비어 있어야
    if (grid.containsKey((row - dr, col - dc)) || grid.containsKey((row + dr * ls.length, col + dc * ls.length))) return -1;
    var cross = 0;
    for (var i = 0; i < ls.length; i++) {
      final c = (row + dr * i, col + dc * i);
      final have = grid[c];
      if (have != null) {
        if (have != ls[i] || (dirs[c]?.contains(across) ?? false)) return -1;
        cross++;
      } else {
        // 빈 칸이면 옆(가로 낱말은 위아래, 세로 낱말은 좌우)도 비어 있어야
        final side1 = (c.$1 - dc, c.$2 - dr), side2 = (c.$1 + dc, c.$2 + dr);
        if (grid.containsKey(side1) || grid.containsKey(side2)) return -1;
      }
    }
    return cross;
  }

  /// 이 낱말이 판과 엇갈려 놓일 수 있는 모든 자리
  List<(Placed, int)> crossPlacements(CrossWord w) {
    final out = <(Placed, int)>[];
    final ls = w.letters;
    final tried = <(int, int, bool)>{};
    for (final p in placed) {
      for (var i = 0; i < p.length; i++) {
        final (r, c) = p.cell(i);
        for (var j = 0; j < ls.length; j++) {
          if (ls[j] != p.w.letters[i]) continue;
          final across = !p.across;
          final row = across ? r : r - j;
          final col = across ? c - j : c;
          if (!tried.add((row, col, across))) continue;
          final cross = fits(w, row, col, across);
          if (cross >= 1) out.add((Placed(w, row, col, across), cross));
        }
      }
    }
    return out;
  }
}

/// 낱말 하나에서 시작해 판을 키운다
_Try _grow(CrossWord start, List<CrossWord> cores, List<CrossWord> pool, int maxWords, int minWords, math.Random? rnd) {
  final t = _Try();
  t.put(Placed(start, 0, 0, true));
  final pending = [for (final w in cores) if (!identical(w, start)) w];
  final unused = [for (final w in pool) if (!identical(w, start)) w];

  // 가장 좋은 엇갈림 자리 (겹침 많이, 판 작게) — rnd 가 있으면 앞자리 몇 개 가운데 하나를 고른다
  (Placed, int)? bestOf(_Try t, Iterable<CrossWord> words, {Set<(int, int)>? mustTouch}) {
    final all = <(Placed, int)>[];
    for (final w in words) {
      for (final (pl, cross) in t.crossPlacements(w)) {
        if (mustTouch != null && !pl.cells.any(mustTouch.contains)) continue;
        all.add((pl, cross * 20 - t.areaWith(pl.cells)));
      }
    }
    if (all.isEmpty) return null;
    all.sort((a, b) => b.$2.compareTo(a.$2));
    return rnd == null ? all.first : all[rnd.nextInt(math.min(3, all.length))];
  }

  while (pending.isNotEmpty && t.placed.length < maxWords) {
    // 1. 중심 낱말이 바로 엇갈리면
    final direct = bestOf(t, pending);
    if (direct != null) {
      t.put(direct.$1);
      pending.remove(direct.$1.w);
      continue;
    }
    // 2. 잇는 낱말 하나를 거쳐서
    List<Placed>? link;
    var linkScore = -1000000000;
    if (t.placed.length + 2 <= maxWords) {
      final want = {for (final c in pending) ...c.letters};
      for (final b in unused) {
        if (!b.letters.any(want.contains)) continue;
        for (final (pb, _) in t.crossPlacements(b)) {
          final t2 = t.copy()..put(pb);
          final m = bestOf(t2, pending, mustTouch: pb.cells.toSet());
          if (m != null && m.$2 - t2.area > linkScore) {
            linkScore = m.$2 - t2.area;
            link = [pb, m.$1];
          }
        }
      }
    }
    // 3. 잇는 낱말 둘을 거쳐서
    if (link == null && t.placed.length + 3 <= maxWords) {
      final want = {for (final c in pending) ...c.letters};
      final second = [for (final b in unused) if (b.letters.any(want.contains)) b];
      for (final b1 in unused) {
        final b1Letters = b1.letters.toSet();
        if (!second.any((b2) => !identical(b2, b1) && b2.letters.any(b1Letters.contains))) continue;
        for (final (pb1, _) in t.crossPlacements(b1)) {
          final t2 = t.copy()..put(pb1);
          final touch1 = pb1.cells.toSet();
          for (final b2 in second) {
            if (identical(b2, b1)) continue;
            for (final (pb2, _) in t2.crossPlacements(b2)) {
              if (!pb2.cells.any(touch1.contains)) continue;
              final t3 = t2.copy()..put(pb2);
              final m = bestOf(t3, pending, mustTouch: pb2.cells.toSet());
              if (m != null && m.$2 - t3.area > linkScore) {
                linkScore = m.$2 - t3.area;
                link = [pb1, pb2, m.$1];
              }
            }
          }
        }
      }
    }
    if (link == null) break; // 남은 중심 낱말은 이을 길이 없다
    for (final pl in link) {
      t.put(pl);
      pending.remove(pl.w);
      unused.remove(pl.w);
    }
  }

  // 판이 작으면 잇는 낱말로 채운다
  while (t.placed.length < minWords && t.placed.length < maxWords) {
    final m = bestOf(t, unused);
    if (m == null) break;
    t.put(m.$1);
    unused.remove(m.$1.w);
  }
  return t;
}

/// 아직 판에 못 들어간 중심 낱말을 잇는 데 필요한 글자 — (판의 글자, 이어야 할 글자)
(List<String>, List<String>) crossNeeds(CrossBoard board, List<CrossWord> words) {
  final grid = {...board.letters.values}.toList();
  final missing = {for (final w in words) if (w.on && w.core && board.skipped.contains(w)) ...w.letters}.toList();
  return (grid, missing);
}

/// AI 에게 물을 글자 짝 "판의 글자|이어야 할 글자" — 못 들어간 낱말마다 고르게 섞어 [max]개까지
List<String> crossPairs(CrossBoard board, List<CrossWord> words, {int max = 120}) {
  // 판에서 아직 한 방향만 쓰는 칸의 글자 (엇갈려 놓일 수 있는 글자)
  final dirs = <(int, int), Set<bool>>{};
  for (final p in board.placed) {
    for (final c in p.cells) {
      (dirs[c] ??= {}).add(p.across);
    }
  }
  final open = <String>{for (final e in board.letters.entries) if ((dirs[e.key]?.length ?? 0) < 2) e.value}.toList();
  final missing = [for (final w in words) if (w.on && w.core && board.skipped.contains(w)) w];
  final perWord = [
    for (final w in missing) [for (final m in {...w.letters}) for (final g in open) if (g != m) '$g|$m'],
  ];
  final out = <String>[];
  final seen = <String>{};
  for (var i = 0; out.length < max; i++) {
    var any = false;
    for (final list in perWord) {
      if (i < list.length) {
        any = true;
        if (seen.add(list[i])) out.add(list[i]);
        if (out.length >= max) break;
      }
    }
    if (!any) break;
  }
  return out;
}

// ── 슬라이드 모양 ────────────────────────────────────────────────────────

/// 슬라이드·판 모양 — 사용자가 정하고 이름 붙여 저장해 둔다
class CrossStyle {
  String name;
  String bg; // 'RRGGBB'
  String? bgImage; // base64
  String? bgImageExt; // png | jpeg
  String font;
  String text; // 열쇠·요점 글자 색
  String title; // 낱말(큰 글자)·제목 색
  String cellFill;
  String cellLine;
  String highlight; // 지금 낱말 칸
  String letter; // 채운 글자 색
  int clueSize; // pt
  int wordSize;
  int pointSize;
  bool showBoard;

  CrossStyle({
    this.name = '기본',
    this.bg = '1E1E2E',
    this.bgImage,
    this.bgImageExt,
    this.font = '맑은 고딕',
    this.text = 'F0F0F5',
    this.title = 'FFFFFF',
    this.cellFill = 'FFFFFF',
    this.cellLine = '33334A',
    this.highlight = '8078E0',
    this.letter = '12121A',
    this.clueSize = 30,
    this.wordSize = 66,
    this.pointSize = 32,
    this.showBoard = true,
  });

  factory CrossStyle.fromJson(Map? j) {
    if (j == null) return CrossStyle();
    final d = CrossStyle();
    String s(String k, String def) => j[k] is String && (j[k] as String).isNotEmpty ? j[k] as String : def;
    int n(String k, int def) => j[k] is num ? (j[k] as num).toInt() : def;
    return CrossStyle(
      name: s('name', d.name),
      bg: s('bg', d.bg),
      bgImage: j['bgImage'] is String ? j['bgImage'] as String : null,
      bgImageExt: j['bgImageExt'] is String ? j['bgImageExt'] as String : null,
      font: s('font', d.font),
      text: s('text', d.text),
      title: s('title', d.title),
      cellFill: s('cellFill', d.cellFill),
      cellLine: s('cellLine', d.cellLine),
      highlight: s('highlight', d.highlight),
      letter: s('letter', d.letter),
      clueSize: n('clueSize', d.clueSize),
      wordSize: n('wordSize', d.wordSize),
      pointSize: n('pointSize', d.pointSize),
      showBoard: j['showBoard'] != false,
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'bg': bg,
        if (bgImage != null) 'bgImage': bgImage,
        if (bgImageExt != null) 'bgImageExt': bgImageExt,
        'font': font,
        'text': text,
        'title': title,
        'cellFill': cellFill,
        'cellLine': cellLine,
        'highlight': highlight,
        'letter': letter,
        'clueSize': clueSize,
        'wordSize': wordSize,
        'pointSize': pointSize,
        'showBoard': showBoard,
      };

  CrossStyle copy() => CrossStyle.fromJson(toJson());
}

/// 설교 하나의 십자말풀이
class CrossPuzzle {
  final List<CrossWord> words;
  CrossStyle style;

  CrossPuzzle(this.words, this.style);

  factory CrossPuzzle.fromJson(Map<String, dynamic>? j) => CrossPuzzle(
        [for (final w in (j?['words'] as List? ?? const [])) if (w is Map) CrossWord.fromJson(w)],
        CrossStyle.fromJson(j?['style'] as Map?),
      );

  Map<String, dynamic> toJson() => {'words': [for (final w in words) w.toJson()], 'style': style.toJson()};
}

// ── 슬라이드 만들기 (파워포인트와 화면 미리보기가 같은 모양을 쓴다) ─────────────

/// 슬라이드 크기 — 16:9, 파워포인트 단위(EMU)
const int kSlideW = 12192000;
const int kSlideH = 6858000;

/// 슬라이드 위 상자 하나 (네모 + 글)
class SlideBox {
  final int x, y, w, h;
  final String? fill;
  final String? line;
  final String text;
  final double size; // pt
  final bool bold;
  final String color;
  final String align; // l | ctr | r
  final String anchor; // t | ctr | b

  const SlideBox(this.x, this.y, this.w, this.h,
      {this.fill, this.line, this.text = '', this.size = 18, this.bold = false, this.color = '000000', this.align = 'ctr', this.anchor = 'ctr'});
}

class SlideSpec {
  final List<SlideBox> boxes;
  final String note; // 발표자 메모 (어느 낱말·어느 차례)
  const SlideSpec(this.boxes, this.note);
}

/// 설교 십자말풀이 슬라이드 차례
/// 표지(빈 판) → 낱말마다 [열쇠(칸 밝게)] [낱말·요점(칸 채움)] → 다 채운 판
List<SlideSpec> buildSlides(CrossBoard board, CrossStyle st, {String title = '', String passage = ''}) {
  final out = <SlideSpec>[];
  final filled = <Placed>{};
  final m = (kSlideW * 0.05).round();

  List<SlideBox> boardBoxes(int top, int bottom, {Placed? hot}) {
    if (board.isEmpty) return [];
    final availW = kSlideW - 2 * m, availH = bottom - top;
    final cell = math.min(availW ~/ board.cols, availH ~/ board.rows).clamp(0, (kSlideH * 0.11).round());
    final bw = cell * board.cols, bh = cell * board.rows;
    final ox = (kSlideW - bw) ~/ 2, oy = top + (availH - bh) ~/ 2;
    final hotCells = hot == null ? <(int, int)>{} : hot.cells.toSet();
    final shown = <(int, int)>{for (final p in filled) ...p.cells};
    final boxes = <SlideBox>[];
    final cellPt = cell / 12700;
    for (final c in board.letters.keys) {
      final x = ox + c.$2 * cell, y = oy + c.$1 * cell;
      final isHot = hotCells.contains(c);
      boxes.add(SlideBox(x, y, cell, cell,
          fill: isHot ? st.highlight : st.cellFill,
          line: st.cellLine,
          text: shown.contains(c) ? board.letters[c]! : '',
          size: cellPt * 0.5,
          bold: true,
          color: isHot ? 'FFFFFF' : st.letter));
      final n = board.numberAt(c);
      if (n != null) {
        boxes.add(SlideBox(x + (cell * 0.04).round(), y + (cell * 0.02).round(), (cell * 0.9).round(), (cell * 0.34).round(),
            text: n, size: math.max(7, cellPt * 0.2), color: isHot ? 'FFFFFF' : '606078', align: 'l', anchor: 't'));
      }
    }
    return boxes;
  }

  String dirName(Placed p) => p.across ? '가로' : '세로';

  // 표지
  out.add(SlideSpec([
    SlideBox(m, (kSlideH * 0.05).round(), kSlideW - 2 * m, (kSlideH * 0.14).round(),
        text: title.isEmpty ? '설교 십자말풀이' : title, size: 40, bold: true, color: st.title),
    if (passage.isNotEmpty)
      SlideBox(m, (kSlideH * 0.18).round(), kSlideW - 2 * m, (kSlideH * 0.07).round(), text: passage, size: 22, color: st.text),
    if (st.showBoard) ...boardBoxes((kSlideH * 0.28).round(), (kSlideH * 0.95).round()),
  ], '표지'));

  for (final p in board.placed) {
    final head = '${dirName(p)} ${p.number}  (${p.length}글자)';
    // 가: 열쇠
    out.add(SlideSpec(
      st.showBoard
          ? [
              ...boardBoxes((kSlideH * 0.04).round(), (kSlideH * 0.70).round(), hot: p),
              SlideBox(m, (kSlideH * 0.73).round(), kSlideW - 2 * m, (kSlideH * 0.07).round(),
                  text: head, size: st.clueSize * 0.7, bold: true, color: st.highlight, align: 'l'),
              SlideBox(m, (kSlideH * 0.80).round(), kSlideW - 2 * m, (kSlideH * 0.17).round(),
                  text: p.w.clue, size: st.clueSize.toDouble(), color: st.text, align: 'l', anchor: 't'),
            ]
          : [
              SlideBox(m, (kSlideH * 0.22).round(), kSlideW - 2 * m, (kSlideH * 0.12).round(),
                  text: head, size: st.clueSize * 0.9, bold: true, color: st.highlight),
              SlideBox(m, (kSlideH * 0.36).round(), kSlideW - 2 * m, (kSlideH * 0.40).round(),
                  text: p.w.clue, size: st.clueSize * 1.2, color: st.text, anchor: 't'),
            ],
      '${p.number}. ${p.w.word} — 열쇠',
    ));
    filled.add(p);
    // 나: 낱말·요점
    out.add(SlideSpec([
      SlideBox(m, (kSlideH * 0.18).round(), kSlideW - 2 * m, (kSlideH * 0.22).round(),
          text: CrossWord.cleanWord(p.w.word), size: st.wordSize.toDouble(), bold: true, color: st.title),
      SlideBox((kSlideW * 0.1).round(), (kSlideH * 0.45).round(), (kSlideW * 0.8).round(), (kSlideH * 0.45).round(),
          text: p.w.point, size: st.pointSize.toDouble(), color: st.text, anchor: 't'),
    ], '${p.number}. ${p.w.word} — 요점'));
  }

  // 다 채운 판
  if (st.showBoard && !board.isEmpty) {
    out.add(SlideSpec([
      SlideBox(m, (kSlideH * 0.03).round(), kSlideW - 2 * m, (kSlideH * 0.1).round(),
          text: title.isEmpty ? '' : title, size: 30, bold: true, color: st.title),
      ...boardBoxes((kSlideH * 0.15).round(), (kSlideH * 0.96).round()),
    ], '다 채운 판'));
  }
  return out;
}

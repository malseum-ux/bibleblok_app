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

  CrossWord({this.word = '', this.clue = '', this.point = '', this.on = true});

  /// 칸에 들어갈 글자들 (띄어쓰기·문장부호 없이)
  List<String> get letters => [for (final r in cleanWord(word).runes) String.fromCharCode(r)];

  static String cleanWord(String w) => w.replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');

  factory CrossWord.fromJson(Map j) => CrossWord(
        word: '${j['word'] ?? ''}',
        clue: '${j['clue'] ?? ''}',
        point: '${j['point'] ?? ''}',
        on: j['on'] != false,
      );

  Map<String, dynamic> toJson() => {'word': word, 'clue': clue, 'point': point, if (!on) 'on': false};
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

/// 한 판에 넣는 낱말 수 상한
const int kCrossMaxWords = 15;

/// 낱말 목록(설교 순서) → 판. 여러 순서로 놓아 보고 가장 많이·작게 들어간 판을 고른다
CrossBoard layoutCross(List<CrossWord> all, {int maxWords = kCrossMaxWords}) {
  final words = [for (final w in all) if (w.on && w.letters.length >= 2) w];
  // 같은 낱말 두 번은 한 번만
  final seen = <String>{};
  final uniq = [for (final w in words) if (seen.add(CrossWord.cleanWord(w.word))) w];
  if (uniq.isEmpty) return CrossBoard(0, 0, {}, [], [for (final w in all) if (w.on) w]);

  final orders = <List<CrossWord>>[
    uniq,
    [...uniq]..sort((a, b) => b.letters.length.compareTo(a.letters.length)),
    [...uniq]..sort((a, b) => _shareScore(b, uniq).compareTo(_shareScore(a, uniq))),
  ];
  final rnd = math.Random(7);
  for (var i = 0; i < 40; i++) {
    orders.add([...uniq]..shuffle(rnd));
  }

  _Try? best;
  for (final order in orders) {
    final t = _place(order, maxWords);
    if (best == null || t.betterThan(best)) best = t;
  }
  final b = best!;

  // 좌표를 0부터로 옮기고, 설교 순서로 번호
  var minR = 1000000000, minC = 1000000000, maxR = -1000000000, maxC = -1000000000;
  for (final (r, c) in b.grid.keys) {
    minR = math.min(minR, r);
    minC = math.min(minC, c);
    maxR = math.max(maxR, r);
    maxC = math.max(maxC, c);
  }
  final placed = [for (final p in b.placed) Placed(p.w, p.row - minR, p.col - minC, p.across)];
  placed.sort((x, y) => uniq.indexOf(x.w).compareTo(uniq.indexOf(y.w)));
  for (var i = 0; i < placed.length; i++) {
    placed[i].number = i + 1;
  }
  final letters = {for (final e in b.grid.entries) (e.key.$1 - minR, e.key.$2 - minC): e.value};
  final inBoard = {for (final p in placed) p.w};
  return CrossBoard(maxR - minR + 1, maxC - minC + 1, letters, placed, [for (final w in all) if (w.on && !inBoard.contains(w)) w]);
}

int _shareScore(CrossWord w, List<CrossWord> all) {
  final mine = w.letters.toSet();
  var n = 0;
  for (final o in all) {
    if (identical(o, w)) continue;
    n += o.letters.where(mine.contains).length;
  }
  return n;
}

class _Try {
  final Map<(int, int), String> grid = {};
  final Map<(int, int), Set<bool>> dirs = {};
  final List<Placed> placed = [];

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

  /// 엇갈린(함께 쓰는) 칸 수 — 많을수록 이어진 판
  int crossings = 0;

  bool betterThan(_Try o) {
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
}

_Try _place(List<CrossWord> order, int maxWords) {
  final t = _Try();
  final pending = [...order];
  t.put(Placed(pending.removeAt(0), 0, 0, true));
  var progress = true;
  while (progress && pending.isNotEmpty && t.placed.length < maxWords) {
    progress = false;
    for (final w in [...pending]) {
      if (t.placed.length >= maxWords) break;
      final ls = w.letters;
      Placed? bestP;
      var bestScore = -1000000000; // (웹에서는 음수 비트 이동이 양수가 되므로 숫자로)
      for (final p in t.placed) {
        for (var i = 0; i < p.length; i++) {
          final (r, c) = p.cell(i);
          for (var j = 0; j < ls.length; j++) {
            if (ls[j] != p.w.letters[i]) continue;
            final across = !p.across;
            final row = across ? r : r - j;
            final col = across ? c - j : c;
            final cross = t.fits(w, row, col, across);
            if (cross < 1) continue;
            // 겹침이 많고 판이 덜 커지는 자리
            final cand = Placed(w, row, col, across);
            final score = cross * 20 - t.areaWith(cand.cells);
            if (score > bestScore) {
              bestScore = score;
              bestP = cand;
            }
          }
        }
      }
      if (bestP != null) {
        t.put(bestP);
        pending.remove(w);
        progress = true;
      }
    }
    // 아무 데도 엇갈려 놓을 수 없으면, 다음 낱말 하나를 판 옆에 따로 놓고 다시 엇갈려 본다
    if (!progress && pending.isNotEmpty && t.placed.length < maxWords) {
      final w = pending.first;
      final alone = _placeAlone(t, w);
      if (alone != null) {
        t.put(alone);
        pending.remove(w);
        progress = true;
      }
    }
  }
  return t;
}

/// 다른 낱말과 닿지 않게 판이 가장 덜 커지는 빈자리
Placed? _placeAlone(_Try t, CrossWord w) {
  final len = w.letters.length;
  final rs = t.grid.keys.map((k) => k.$1), cs = t.grid.keys.map((k) => k.$2);
  final minR = rs.reduce(math.min), maxR = rs.reduce(math.max), minC = cs.reduce(math.min), maxC = cs.reduce(math.max);
  Placed? best;
  var bestArea = 1000000000;
  for (final across in [true, false]) {
    for (var r = minR - (across ? 2 : len + 1); r <= maxR + 2; r++) {
      for (var c = minC - (across ? len + 1 : 2); c <= maxC + 2; c++) {
        if (t.fits(w, r, c, across) != 0) continue;
        // 기존 글자와 맞닿지(대각선 포함) 않게 한 칸 띄운다
        var touch = false;
        for (var i = 0; i < len && !touch; i++) {
          final (cr, cc) = across ? (r, c + i) : (r + i, c);
          for (var dr = -1; dr <= 1 && !touch; dr++) {
            for (var dc = -1; dc <= 1; dc++) {
              if (t.grid.containsKey((cr + dr, cc + dc))) {
                touch = true;
                break;
              }
            }
          }
        }
        if (touch) continue;
        final cand = Placed(w, r, c, across);
        final a = t.areaWith(cand.cells);
        if (a < bestArea) {
          bestArea = a;
          best = cand;
        }
      }
    }
  }
  return best;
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

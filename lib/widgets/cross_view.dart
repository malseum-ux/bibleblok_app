// 오른쪽 창 [십자말풀이] 탭 — 원고에서 낱말 고르기 · 판 짜기 · 슬라이드 모양 · 파워포인트 내보내기
//
// 낱말 목록 순서 = 설교 순서 = 번호 순서.
// 슬라이드: 표지(빈 판) → 낱말마다 [열쇠(칸 밝게)] [낱말·요점] → 다 채운 판. 엔터 한 번에 한 장.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/cross_puzzle.dart';
import '../services/file_io.dart';
import '../services/pptx_writer.dart';
import '../services/prompts.dart';
import '../theme/app_colors.dart';
import 'step_widgets.dart';

const _stylesPref = 'bibleblok-cross-styles';
const _fonts = ['맑은 고딕', 'Apple SD Gothic Neo', '나눔고딕', '나눔명조', '나눔스퀘어', 'Noto Sans KR', '굴림', '바탕'];
const _swatches = ['FFFFFF', 'F0F0F5', '12121A', '1E1E2E', '33334A', '534AB7', '8078E0', 'F0EEFF', 'D99A1E', '66BB6A', 'EF5350', '2563EB'];

Color _hex(String h) => Color(int.parse('FF${h.padLeft(6, '0').substring(0, 6)}', radix: 16));

class CrossView extends StatefulWidget {
  final CrossPuzzle puzzle;
  final String lang;
  final String bible;
  final String? title;
  final String? passage;

  /// 지금 설교문작성 탭의 원고 (서식 없는 글)
  final String Function() draftText;
  final VoidCallback onChanged;

  const CrossView({
    super.key,
    required this.puzzle,
    required this.lang,
    required this.bible,
    required this.title,
    required this.passage,
    required this.draftText,
    required this.onChanged,
  });

  @override
  State<CrossView> createState() => CrossViewState();
}

class CrossViewState extends State<CrossView> {
  CrossPuzzle get p => widget.puzzle;
  bool get ko => widget.lang != 'en';
  late CrossBoard board = layoutCross(p.words);
  bool busy = false;
  String busyText = '';
  String? message;
  Timer? _relayout;
  String _lastLinkInfo = '';

  @override
  void dispose() {
    _relayout?.cancel();
    super.dispose();
  }

  void _changed({bool relayout = false, bool now = false}) {
    widget.onChanged();
    if (!relayout) return;
    _relayout?.cancel();
    if (now) {
      setState(() => board = layoutCross(p.words));
    } else {
      _relayout = Timer(const Duration(milliseconds: 450), () {
        if (mounted) setState(() => board = layoutCross(p.words));
      });
    }
  }

  // ── AI 로 낱말 고르기 ──

  /// 원고 — 단락마다 번호를 붙여 보낸다 (설교 순서를 지키도록)
  String? _numberedDraft() {
    final draft = widget.draftText().trim();
    if (draft.isEmpty) {
      setState(() => message = ko ? '설교문작성 탭에 원고를 먼저 써 주세요.' : 'Write the sermon first.');
      return null;
    }
    final paras = draft.split(RegExp(r'\n+')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    return [for (var i = 0; i < paras.length; i++) '[${i + 1}] ${paras[i]}'].join('\n');
  }

  /// 원고에서 중심 낱말을 고르고, 잇는 낱말을 찾아 하나로 이어진 판을 만든다
  Future<void> pickWithAi() async {
    final numbered = _numberedDraft();
    if (numbered == null) return;
    if (p.words.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(ko ? '지금 낱말 목록을 새로 고른 낱말로 바꿉니다.' : 'Replace the current words?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ko ? '취소' : 'Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ko ? '바꾸기' : 'Replace')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      busy = true;
      busyText = ko ? '중심 낱말을 고르는 중...' : 'Picking key words...';
      message = null;
    });
    try {
      final text = await crossWordsFromDraft(numbered, widget.passage, widget.title, widget.lang, widget.bible, (t) {
        final n = RegExp(r'"word"').allMatches(t).length;
        if (mounted) setState(() => busyText = ko ? '중심 낱말을 고르는 중... $n' : 'Picking key words... $n');
      });
      final cores = parseCrossWords(text);
      if (cores.isEmpty) throw Exception(ko ? '낱말을 받지 못했습니다' : 'No words');
      // 중심 낱말은 10개까지 — 넘치면 나머지는 잇는 낱말 후보로
      for (var i = 10; i < cores.length; i++) {
        cores[i].core = false;
      }
      await _connect(numbered, cores);
    } catch (e) {
      if (mounted) setState(() => message = '${ko ? '낱말 고르기 실패' : 'Failed'}: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// 지금 목록으로 판 잇기 — 못 들어간 중심 낱말을 잇는 낱말을 더 찾는다
  Future<void> connectNow() async {
    final numbered = _numberedDraft();
    if (numbered == null || p.words.isEmpty) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await _connect(numbered, [...p.words]);
    } catch (e) {
      if (mounted) setState(() => message = '${ko ? '판 잇기 실패' : 'Failed'}: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// 잇는 낱말을 최대 3번 받아 판을 잇고, 쓴 낱말만 남겨 설교 순서로 늘어놓는다
  /// 앱이 "판의 글자|이어야 할 글자" 짝을 정해 묻고, AI 는 두 글자를 다 가진 낱말만 고른다
  Future<void> _connect(String numbered, List<CrossWord> start) async {
    final words = [...start];
    var b = layoutCross(words);
    var received = 0, accepted = 0, asked = 0;
    for (var round = 1; round <= 3; round++) {
      final missing = [for (final w in words) if (w.on && w.core && b.skipped.contains(w)) w];
      if (missing.isEmpty && b.placed.length >= kCrossMinWords) break;
      final pairs = crossPairs(b, words);
      final (grid, _) = crossNeeds(b, words);
      // 중심 낱말이 다 들어갔는데 판이 작으면 판의 글자로 촘촘하게
      final singles = missing.isEmpty ? grid : const <String>[];
      if (pairs.isEmpty && singles.isEmpty) break;
      asked++;
      if (mounted) setState(() => busyText = ko ? '판을 잇는 낱말을 찾는 중... ($round/3)' : 'Finding linking words... ($round/3)');
      final text = await crossPairWords(numbered, widget.passage, widget.title, widget.bible, pairs, singles,
          [for (final w in words) CrossWord.cleanWord(w.word)], null);
      final have = {for (final w in words) CrossWord.cleanWord(w.word)};
      final useful = {...grid, for (final w in missing) ...w.letters};
      for (final w in parseCrossWords(text, core: false)) {
        received++;
        // 판이나 이어야 할 글자를 하나라도 가진 낱말만
        if (have.add(CrossWord.cleanWord(w.word)) && w.letters.length >= 2 && w.letters.any(useful.contains)) {
          words.add(w);
          accepted++;
        }
      }
      b = layoutCross(words);
    }
    _lastLinkInfo = ko
        ? ' (잇는 낱말: AI에 $asked번 물어 $received개 받음, 글자가 맞는 $accepted개 가운데 판에 ${b.placed.where((pl) => !pl.w.core).length}개 씀)'
        : ' (asked $asked×, got $received, usable $accepted)';
    // 판에 쓴 낱말 + 못 들어간 중심 낱말만 남기고, 단락 순서로 (같은 단락은 중심 낱말 먼저)
    final used = {for (final pl in b.placed) pl.w};
    final keep = [for (final w in words) if (used.contains(w) || (w.core && w.on) || !w.on) w];
    final order = {for (var i = 0; i < keep.length; i++) keep[i]: i};
    keep.sort((x, y) {
      final px = x.para > 0 ? x.para : 1 << 20, py = y.para > 0 ? y.para : 1 << 20;
      if (px != py) return px.compareTo(py);
      if (x.core != y.core) return x.core ? -1 : 1;
      return order[x]!.compareTo(order[y]!);
    });
    p.words
      ..clear()
      ..addAll(keep);
    _changed();
    if (!mounted) return;
    setState(() {
      board = layoutCross(p.words);
      final cores = p.words.where((w) => w.core && w.on).length;
      final coresIn = board.placed.where((pl) => pl.w.core).length;
      final links = board.placed.length - coresIn;
      message = ko
          ? '중심 낱말 $cores개 가운데 $coresIn개를 잇는 낱말 $links개로 이어 판 하나를 만들었습니다.${coresIn < cores ? ' 못 들어간 낱말은 [판 잇기]로 다시 찾아볼 수 있습니다.' : ''}$_lastLinkInfo'
          : '$coresIn of $cores key words linked with $links linking words.$_lastLinkInfo';
    });
  }

  void addWord() {
    p.words.add(CrossWord());
    _changed();
    setState(() {});
  }

  void removeWord(CrossWord w) {
    p.words.remove(w);
    _changed(relayout: true, now: true);
  }

  void moveWord(CrossWord w, int dir) {
    final i = p.words.indexOf(w), j = i + dir;
    if (j < 0 || j >= p.words.length) return;
    p.words
      ..removeAt(i)
      ..insert(j, w);
    _changed(relayout: true, now: true);
  }

  // ── 내보내기 ──

  List<SlideSpec> get slides => buildSlides(board, p.style, title: widget.title ?? '', passage: widget.passage ?? '');

  Future<void> exportPptx() async {
    if (board.isEmpty) return;
    final bytes = buildPptx(slides, p.style, title: widget.title ?? '');
    final base = (widget.title ?? '').trim().isEmpty ? (ko ? '설교' : 'Sermon') : widget.title!.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ');
    final ok = await saveBytesFile('$base ${ko ? '십자말풀이' : 'crossword'}.pptx', bytes,
        'application/vnd.openxmlformats-officedocument.presentationml.presentation');
    if (mounted && ok) setState(() => message = ko ? '파워포인트 파일을 저장했습니다. 키노트에서도 열립니다.' : 'Saved .pptx (opens in Keynote too).');
  }

  void preview() {
    if (board.isEmpty) return;
    showDialog(context: context, builder: (_) => SlidePreviewDialog(slides: slides, style: p.style, lang: widget.lang));
  }

  Future<void> editStyle() async {
    final next = await showDialog<CrossStyle>(context: context, builder: (_) => CrossStyleDialog(style: p.style.copy(), lang: widget.lang));
    if (next == null) return;
    p.style = next;
    _changed();
    setState(() {});
  }

  // ── 그리기 ──

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final numbers = {for (final pl in board.placed) pl.w: pl};
    final skipped = board.skipped.toSet();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.border))),
        child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          TextButton(
            key: const ValueKey('cross-ai'),
            onPressed: busy ? null : pickWithAi,
            style: TextButton.styleFrom(
              backgroundColor: c.accent,
              foregroundColor: Colors.white,
              disabledBackgroundColor: c.border,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            child: Text(busy ? busyText : (ko ? '원고에서 낱말 고르기' : 'Pick words from sermon')),
          ),
          SmallButton(key: const ValueKey('cross-connect'), label: ko ? '판 잇기' : 'Link board', onPressed: busy || p.words.isEmpty ? null : connectNow),
          SmallButton(key: const ValueKey('cross-add'), label: ko ? '+ 낱말' : '+ Word', onPressed: busy ? null : addWord),
          SmallButton(key: const ValueKey('cross-style'), label: ko ? '모양' : 'Style', onPressed: editStyle),
          SmallButton(
            key: const ValueKey('cross-show-board'),
            label: ko ? '판 보이기' : 'Show board',
            active: p.style.showBoard,
            onPressed: () {
              p.style.showBoard = !p.style.showBoard;
              _changed();
              setState(() {});
            },
          ),
          SmallButton(key: const ValueKey('cross-preview'), label: ko ? '슬라이드 미리 보기' : 'Preview', onPressed: board.isEmpty ? null : preview),
          SmallButton(key: const ValueKey('cross-export'), label: ko ? '파워포인트로 내보내기' : 'Export .pptx', onPressed: board.isEmpty ? null : exportPptx),
        ]),
      ),
      Expanded(
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 30), children: [
          if (message != null)
            Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(message!, style: TextStyle(fontSize: 12, color: c.accent))),
          if (p.words.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 30),
              child: Text(
                ko
                    ? '설교문작성 탭의 원고에서 중심 낱말을 고르고, 그 낱말들을 잇는 낱말을 더해 하나로 이어진 판을 만듭니다.\n[원고에서 낱말 고르기]를 누르거나 [+ 낱말]로 직접 넣으세요.\n낱말 목록 순서가 설교 순서이고, 번호도 그 순서로 붙습니다.'
                    : 'Build a sermon crossword from your manuscript.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.7, color: c.textMuted),
              ),
            )
          else ...[
            Text(
              ko
                  ? '판 ${board.rows}×${board.cols} · ${board.placed.length}개 들어감 (중심 ${board.placed.where((pl) => pl.w.core).length} · 잇는 ${board.placed.where((pl) => !pl.w.core).length})${skipped.where((w) => w.core).isEmpty ? '' : ' · 중심 낱말 ${skipped.where((w) => w.core).length}개 못 들어감'}'
                  : '${board.rows}×${board.cols} · ${board.placed.length} placed',
              style: TextStyle(fontSize: 12, color: c.textMuted),
            ),
            const SizedBox(height: 8),
            if (!board.isEmpty) CrossBoardView(board: board, style: p.style),
            const SizedBox(height: 14),
            for (var i = 0; i < p.words.length; i++)
              _WordRow(
                key: ObjectKey(p.words[i]),
                word: p.words[i],
                placed: numbers[p.words[i]],
                skipped: skipped.contains(p.words[i]),
                lang: widget.lang,
                first: i == 0,
                last: i == p.words.length - 1,
                onChanged: (relayout) => _changed(relayout: relayout),
                onToggle: () => _changed(relayout: true, now: true),
                onRemove: () => removeWord(p.words[i]),
                onMove: (d) => moveWord(p.words[i], d),
              ),
          ],
        ]),
      ),
    ]);
  }
}

/// AI 글 → 낱말 목록
List<CrossWord> parseCrossWords(String text, {bool core = true}) {
  final a = text.indexOf('{'), b = text.lastIndexOf('}');
  if (a < 0 || b <= a) return [];
  try {
    final j = jsonDecode(text.substring(a, b + 1));
    final list = j is Map ? j['words'] : null;
    if (list is! List) return [];
    final seen = <String>{};
    return [
      for (final w in list)
        if (w is Map && CrossWord.cleanWord('${w['word'] ?? ''}').isNotEmpty && seen.add(CrossWord.cleanWord('${w['word']}')))
          CrossWord(
            word: CrossWord.cleanWord('${w['word']}'),
            clue: '${w['clue'] ?? ''}'.trim(),
            point: '${w['point'] ?? ''}'.trim(),
            core: core,
            para: w['para'] is num ? (w['para'] as num).toInt() : (int.tryParse('${w['para']}') ?? 0),
          ),
    ];
  } catch (_) {
    return [];
  }
}

class _WordRow extends StatefulWidget {
  final CrossWord word;
  final Placed? placed;
  final bool skipped;
  final String lang;
  final bool first, last;
  final void Function(bool relayout) onChanged;
  final VoidCallback onToggle, onRemove;
  final void Function(int dir) onMove;

  const _WordRow({
    super.key,
    required this.word,
    required this.placed,
    required this.skipped,
    required this.lang,
    required this.first,
    required this.last,
    required this.onChanged,
    required this.onToggle,
    required this.onRemove,
    required this.onMove,
  });

  @override
  State<_WordRow> createState() => _WordRowState();
}

class _WordRowState extends State<_WordRow> {
  late final wordCtrl = TextEditingController(text: widget.word.word);
  late final clueCtrl = TextEditingController(text: widget.word.clue);
  late final pointCtrl = TextEditingController(text: widget.word.point);

  @override
  void dispose() {
    wordCtrl.dispose();
    clueCtrl.dispose();
    pointCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ko = widget.lang != 'en';
    final w = widget.word;
    final pl = widget.placed;
    InputDecoration deco(String hint) => InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: TextStyle(fontSize: 12, color: c.textMuted),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: BorderSide(color: c.border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(5), borderSide: BorderSide(color: c.border)),
        );
    Widget icon(IconData i, VoidCallback? on, String tip) => IconButton(
          tooltip: tip,
          onPressed: on,
          icon: Icon(i, size: 17),
          color: c.textMuted,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
        );
    final status = !w.on
        ? (ko ? '뺌' : 'off')
        : pl != null
            ? '${pl.across ? (ko ? '가로' : 'A') : (ko ? '세로' : 'D')} ${pl.number}'
            : w.letters.length < 2
                ? (ko ? '두 글자 이상' : '2+ letters')
                : (widget.skipped ? (w.core ? (ko ? '판에 못 들어감' : 'not placed') : (ko ? '판에 안 씀' : 'unused')) : '');
    return Opacity(
      opacity: w.on ? 1 : 0.5,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(6, 6, 8, 8),
        decoration: BoxDecoration(
          color: c.bgCard,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: pl != null ? c.accent.withValues(alpha: 0.5) : c.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Checkbox(
              value: w.on,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (v) {
                w.on = v ?? true;
                widget.onToggle();
              },
            ),
            SizedBox(
              width: 92,
              child: Text(status,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pl != null ? c.accent : AppColors.danger.withValues(alpha: 0.8))),
            ),
            SizedBox(
              width: 130,
              child: TextField(
                controller: wordCtrl,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
                decoration: deco(ko ? '낱말' : 'Word'),
                onChanged: (v) {
                  w.word = v;
                  widget.onChanged(true);
                },
              ),
            ),
            const SizedBox(width: 6),
            // 중심 낱말 / 잇는 낱말 바꾸기
            InkWell(
              onTap: () {
                w.core = !w.core;
                widget.onToggle();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: w.core ? c.accentLight : Colors.transparent,
                  border: Border.all(color: w.core ? c.accent : c.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(w.core ? (ko ? '중심 낱말' : 'Key') : (ko ? '잇는 낱말' : 'Link'),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: w.core ? c.accent : c.textMuted)),
              ),
            ),
            const Spacer(),
            icon(Icons.arrow_upward, widget.first ? null : () => widget.onMove(-1), ko ? '앞으로' : 'Up'),
            icon(Icons.arrow_downward, widget.last ? null : () => widget.onMove(1), ko ? '뒤로' : 'Down'),
            icon(Icons.close, widget.onRemove, ko ? '지우기' : 'Delete'),
          ]),
          const SizedBox(height: 6),
          TextField(
            controller: clueCtrl,
            maxLines: null,
            style: TextStyle(fontSize: 12.5, color: c.text),
            decoration: deco(ko ? '열쇠 (회중이 맞힐 뜻풀이)' : 'Clue'),
            onChanged: (v) {
              w.clue = v;
              widget.onChanged(false);
            },
          ),
          const SizedBox(height: 6),
          TextField(
            controller: pointCtrl,
            maxLines: null,
            style: TextStyle(fontSize: 12.5, color: c.text),
            decoration: deco(ko ? '요점 (엔터 두 번째에 크게 나오는 단락 요점)' : 'Point'),
            onChanged: (v) {
              w.point = v;
              widget.onChanged(false);
            },
          ),
        ]),
      ),
    );
  }
}

/// 판 미리보기 (정답 글자를 채워 보여 준다)
class CrossBoardView extends StatelessWidget {
  final CrossBoard board;
  final CrossStyle style;
  const CrossBoardView({super.key, required this.board, required this.style});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final cell = math.min(36.0, box.maxWidth / board.cols);
      return Container(
        key: const ValueKey('cross-board'),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _hex(style.bg), borderRadius: BorderRadius.circular(8)),
        child: SizedBox(
          width: cell * board.cols,
          height: cell * board.rows,
          child: Stack(children: [
            for (final e in board.letters.entries)
              Positioned(
                left: e.key.$2 * cell,
                top: e.key.$1 * cell,
                width: cell,
                height: cell,
                child: Container(
                  decoration: BoxDecoration(color: _hex(style.cellFill), border: Border.all(color: _hex(style.cellLine), width: 0.8)),
                  child: Stack(children: [
                    Center(child: Text(e.value, style: TextStyle(fontSize: cell * 0.48, fontWeight: FontWeight.w700, color: _hex(style.letter)))),
                    if (board.numberAt(e.key) != null)
                      Positioned(left: 2, top: 1, child: Text(board.numberAt(e.key)!, style: TextStyle(fontSize: math.max(7, cell * 0.22), color: const Color(0xFF606078)))),
                  ]),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

// ── 슬라이드 미리 보기 (엔터·→ 다음, ← 앞) ──────────────────────────────────

class SlidePreviewDialog extends StatefulWidget {
  final List<SlideSpec> slides;
  final CrossStyle style;
  final String lang;
  const SlidePreviewDialog({super.key, required this.slides, required this.style, required this.lang});

  @override
  State<SlidePreviewDialog> createState() => _SlidePreviewDialogState();
}

class _SlidePreviewDialogState extends State<SlidePreviewDialog> {
  int i = 0;
  final focus = FocusNode();

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void go(int d) => setState(() => i = (i + d).clamp(0, widget.slides.length - 1));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final ko = widget.lang != 'en';
    final size = MediaQuery.sizeOf(context);
    final w = math.min(size.width - 80, (size.height - 160) * 16 / 9);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: KeyboardListener(
        focusNode: focus,
        autofocus: true,
        onKeyEvent: (e) {
          if (e is! KeyDownEvent) return;
          final k = e.logicalKey;
          if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.arrowDown) go(1);
          if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.backspace) go(-1);
          if (k == LogicalKeyboardKey.escape) Navigator.pop(context);
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            GestureDetector(
              onTap: () => go(1),
              child: SizedBox(width: w, height: w * 9 / 16, child: SlideView(slide: widget.slides[i], style: widget.style)),
            ),
            const SizedBox(height: 10),
            Row(children: [
              IconButton(onPressed: i == 0 ? null : () => go(-1), icon: const Icon(Icons.chevron_left)),
              Text('${i + 1} / ${widget.slides.length}  ·  ${widget.slides[i].note}', style: TextStyle(fontSize: 12.5, color: c.textMuted)),
              IconButton(onPressed: i == widget.slides.length - 1 ? null : () => go(1), icon: const Icon(Icons.chevron_right)),
              const Spacer(),
              Text(ko ? '엔터·→ 다음, ← 앞' : 'Enter/→ next, ← back', style: TextStyle(fontSize: 11.5, color: c.textMuted)),
              const SizedBox(width: 12),
              TextButton(onPressed: () => Navigator.pop(context), child: Text(ko ? '닫기' : 'Close')),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// 슬라이드 한 장 — 파워포인트와 같은 자리·크기로 그린다
class SlideView extends StatelessWidget {
  final SlideSpec slide;
  final CrossStyle style;
  const SlideView({super.key, required this.slide, required this.style});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final k = box.maxWidth / kSlideW; // EMU → 화면
      final pt = box.maxWidth / (kSlideW / 12700); // pt → 화면
      final img = style.bgImage;
      return ClipRect(
        child: Container(
          decoration: BoxDecoration(
            color: _hex(style.bg),
            image: img != null && img.isNotEmpty ? DecorationImage(image: MemoryImage(base64Decode(img)), fit: BoxFit.fill) : null,
          ),
          child: Stack(children: [
            for (final b in slide.boxes)
              Positioned(
                left: b.x * k,
                top: b.y * k,
                width: b.w * k,
                height: b.h * k,
                child: Container(
                  decoration: BoxDecoration(
                    color: b.fill == null ? null : _hex(b.fill!),
                    border: b.line == null ? null : Border.all(color: _hex(b.line!), width: 1.5 * pt),
                  ),
                  padding: EdgeInsets.symmetric(horizontal: 3.6 * pt, vertical: 1.8 * pt),
                  alignment: Alignment(
                    b.align == 'l' ? -1 : (b.align == 'r' ? 1 : 0),
                    b.anchor == 't' ? -1 : (b.anchor == 'b' ? 1 : 0),
                  ),
                  child: Text(
                    b.text,
                    textAlign: b.align == 'l' ? TextAlign.left : (b.align == 'r' ? TextAlign.right : TextAlign.center),
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: style.font,
                      fontSize: math.max(1, b.size * pt),
                      height: 1.2,
                      fontWeight: b.bold ? FontWeight.w700 : FontWeight.w400,
                      color: _hex(b.color),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

// ── 모양 설정 ─────────────────────────────────────────────────────────────

class CrossStyleDialog extends StatefulWidget {
  final CrossStyle style;
  final String lang;
  const CrossStyleDialog({super.key, required this.style, required this.lang});

  @override
  State<CrossStyleDialog> createState() => _CrossStyleDialogState();
}

class _CrossStyleDialogState extends State<CrossStyleDialog> {
  late CrossStyle st = widget.style;
  List<CrossStyle> saved = [];
  late final nameCtrl = TextEditingController(text: st.name);

  bool get ko => widget.lang != 'en';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_stylesPref);
    if (raw == null || !mounted) return;
    try {
      setState(() => saved = [for (final j in jsonDecode(raw) as List) if (j is Map) CrossStyle.fromJson(j)]);
    } catch (_) {}
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_stylesPref, jsonEncode([for (final s in saved) s.toJson()]));
  }

  Future<void> saveAs() async {
    final name = nameCtrl.text.trim().isEmpty ? (ko ? '내 모양' : 'My style') : nameCtrl.text.trim();
    st.name = name;
    saved.removeWhere((s) => s.name == name);
    saved.add(st.copy());
    await _persist();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(ko ? '"$name" 모양을 저장했습니다.' : 'Saved "$name".')));
    }
  }

  Future<void> deleteSaved(CrossStyle s) async {
    saved.remove(s);
    await _persist();
    if (mounted) setState(() {});
  }

  Future<void> pickImage() async {
    final r = await pickImageFile();
    if (r == null) return;
    final (bytes, ext) = r;
    if (bytes.length > 3 * 1024 * 1024) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(ko ? '3MB 이하 그림을 골라 주세요.' : 'Pick an image under 3MB.')));
      }
      return;
    }
    setState(() {
      st.bgImage = base64Encode(bytes);
      st.bgImageExt = ext;
    });
  }

  Widget colorRow(String label, String value, void Function(String) set) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.text))),
        Container(width: 22, height: 22, decoration: BoxDecoration(color: _hex(value), border: Border.all(color: c.border), borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 6),
        SizedBox(
          width: 82,
          child: TextFormField(
            key: ValueKey('$label-$value'),
            initialValue: '#$value',
            style: TextStyle(fontSize: 12, color: c.text),
            decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6), border: OutlineInputBorder()),
            onFieldSubmitted: (v) {
              final h = v.replaceAll('#', '').trim().toUpperCase();
              if (RegExp(r'^[0-9A-F]{6}$').hasMatch(h)) setState(() => set(h));
            },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Wrap(spacing: 3, runSpacing: 3, children: [
            for (final s in _swatches)
              InkWell(
                onTap: () => setState(() => set(s)),
                child: Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(color: _hex(s), border: Border.all(color: s == value ? c.accent : c.border, width: s == value ? 2 : 1), borderRadius: BorderRadius.circular(3)),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget sizeRow(String label, int value, void Function(int) set) {
    final c = context.c;
    return Row(children: [
      SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 12.5, color: c.text))),
      Expanded(child: Slider(value: value.toDouble(), min: 14, max: 96, divisions: 82, onChanged: (v) => setState(() => set(v.round())))),
      SizedBox(width: 44, child: Text('${value}pt', style: TextStyle(fontSize: 12, color: c.textMuted))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // 미리보기용 작은 판
    final demo = layoutCross([
      CrossWord(word: '아브라함', clue: '믿음의 조상', point: '갈 바를 알지 못하고 나아간 믿음'),
      CrossWord(word: '아버지', clue: '…'),
      CrossWord(word: '사라', clue: '…'),
    ]);
    final demoSlides = buildSlides(demo, st, title: ko ? '설교 제목' : 'Title', passage: '창 12:1-9');
    return AlertDialog(
      title: Text(ko ? '슬라이드·판 모양' : 'Slide style', style: const TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (saved.isNotEmpty) ...[
              Text(ko ? '저장해 둔 모양' : 'Saved styles', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.textMuted)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final s in saved)
                  InputChip(
                    label: Text(s.name, style: const TextStyle(fontSize: 12)),
                    onPressed: () => setState(() {
                      st = s.copy();
                      nameCtrl.text = st.name;
                    }),
                    onDeleted: () => deleteSaved(s),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            Row(children: [
              Expanded(child: AspectRatio(aspectRatio: 16 / 9, child: SlideView(slide: demoSlides[1], style: st))),
              const SizedBox(width: 8),
              Expanded(child: AspectRatio(aspectRatio: 16 / 9, child: SlideView(slide: demoSlides[2], style: st))),
            ]),
            const SizedBox(height: 14),
            colorRow(ko ? '바탕' : 'Background', st.bg, (v) => st.bg = v),
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 92),
              child: Row(children: [
                SmallButton(label: ko ? '바탕 그림 고르기' : 'Background image', onPressed: pickImage),
                const SizedBox(width: 6),
                if (st.bgImage != null)
                  SmallButton(
                    label: ko ? '그림 빼기' : 'Remove image',
                    onPressed: () => setState(() {
                      st.bgImage = null;
                      st.bgImageExt = null;
                    }),
                  ),
              ]),
            ),
            colorRow(ko ? '제목·낱말' : 'Title/word', st.title, (v) => st.title = v),
            colorRow(ko ? '열쇠·요점' : 'Clue/point', st.text, (v) => st.text = v),
            colorRow(ko ? '칸' : 'Cell', st.cellFill, (v) => st.cellFill = v),
            colorRow(ko ? '칸 테두리' : 'Cell line', st.cellLine, (v) => st.cellLine = v),
            colorRow(ko ? '지금 낱말 칸' : 'Highlight', st.highlight, (v) => st.highlight = v),
            colorRow(ko ? '칸 글자' : 'Letters', st.letter, (v) => st.letter = v),
            Row(children: [
              SizedBox(width: 92, child: Text(ko ? '글꼴' : 'Font', style: TextStyle(fontSize: 12.5, color: c.text))),
              DropdownButton<String>(
                value: _fonts.contains(st.font) ? st.font : _fonts.first,
                items: [for (final f in _fonts) DropdownMenuItem(value: f, child: Text(f, style: const TextStyle(fontSize: 13)))],
                onChanged: (v) => setState(() => st.font = v ?? st.font),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(ko ? '발표하는 컴퓨터에 있는 글꼴이어야 합니다. 윈도우는 맑은 고딕, 맥은 Apple SD Gothic Neo.' : 'Font must exist on the presenting computer.',
                    style: TextStyle(fontSize: 11, color: c.textMuted)),
              ),
            ]),
            sizeRow(ko ? '열쇠 글자' : 'Clue size', st.clueSize, (v) => st.clueSize = v),
            sizeRow(ko ? '낱말 글자' : 'Word size', st.wordSize, (v) => st.wordSize = v),
            sizeRow(ko ? '요점 글자' : 'Point size', st.pointSize, (v) => st.pointSize = v),
            Row(children: [
              SizedBox(width: 92, child: Text(ko ? '처음 판' : 'Board', style: TextStyle(fontSize: 12.5, color: c.text))),
              Switch(value: st.showBoard, onChanged: (v) => setState(() => st.showBoard = v)),
              Text(st.showBoard ? (ko ? '판 보이기' : 'Shown') : (ko ? '판 감추기 (열쇠·요점만)' : 'Hidden'), style: TextStyle(fontSize: 12, color: c.textMuted)),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              SizedBox(width: 92, child: Text(ko ? '모양 이름' : 'Name', style: TextStyle(fontSize: 12.5, color: c.text))),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: nameCtrl,
                  style: TextStyle(fontSize: 13, color: c.text),
                  decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7), border: OutlineInputBorder()),
                ),
              ),
              const SizedBox(width: 8),
              SmallButton(label: ko ? '이 이름으로 저장해 두기' : 'Save style', onPressed: saveAs),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            st = CrossStyle();
            nameCtrl.text = st.name;
          }),
          child: Text(ko ? '기본 모양으로' : 'Reset'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(ko ? '취소' : 'Cancel')),
        FilledButton(
          onPressed: () {
            st.name = nameCtrl.text.trim().isEmpty ? st.name : nameCtrl.text.trim();
            Navigator.pop(context, st);
          },
          child: Text(ko ? '적용' : 'Apply'),
        ),
      ],
    );
  }
}

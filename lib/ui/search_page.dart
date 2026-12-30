import 'dart:async';

import 'package:flutter/material.dart' hide Page;

import '../data/api.dart';
import 'app.dart';
import 'common.dart';
import 'look.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.query});
  final String? query;
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _app = context.app;
  late final _field = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  SearchFilter _filter = const SearchFilter();
  String _asked = '';
  List<String> _ideas = const [];
  Timer? _soon;
  int _turn = 0;
  Pager? _found;
  bool _typing = true;

  @override
  void initState() {
    super.initState();
    if (widget.query != null) {
      _go(widget.query!);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    _found?.dispose();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed(String s) {
    setState(() => _typing = true);
    _soon?.cancel();
    _soon = Timer(const Duration(milliseconds: 160), () async {
      final turn = ++_turn;
      try {
        final got = await _app.tube.suggestions(s);
        if (mounted && turn == _turn) setState(() => _ideas = got);
      } catch (e) {
        debugPrint('suggestions: $e');
      }
    });
  }

  void _go(String q) {
    q = q.trim();
    if (q.isEmpty) return;
    _soon?.cancel();
    _turn++;
    _field.text = q;
    _focus.unfocus();
    if (!_app.settings.pauseSearches) _app.library.searched(q);
    if (q != _asked) _filter = const SearchFilter();
    _asked = q;
    _ask();
  }

  void _ask() {
    _found?.dispose();
    final (q, f) = (_asked, _filter);
    setState(() {
      _typing = false;
      _found = Pager((token) => token == null ? _app.tube.search(q, f) : _app.tube.more(token, search: true))..start();
    });
  }

  Future<void> _speak() async {
    final said = await _app.window.listen();
    if (said != null && mounted) _go(said);
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return PopScope(
      canPop: !_typing || _found == null,
      onPopInvokedWithResult: (did, _) {
        if (!did) {
          _focus.unfocus();
          setState(() {
            _typing = false;
            _field.text = _asked;
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 52,
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.maybePop(context),
          ),
          title: Container(
            height: 38,
            padding: const EdgeInsets.only(left: 14),
            decoration: BoxDecoration(color: l.chip, borderRadius: BorderRadius.circular(19)),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _field,
                    focusNode: _focus,
                    onChanged: _typed,
                    onTap: () => setState(() => _typing = true),
                    onSubmitted: _go,
                    textInputAction: TextInputAction.search,
                    cursorColor: l.link,
                    style: TextStyle(fontSize: 16, color: l.text),
                    decoration: InputDecoration.collapsed(
                      hintText: 'Search MyTube',
                      hintStyle: TextStyle(color: l.soft),
                    ),
                  ),
                ),
                if (_field.text.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _field.clear();
                      _focus.requestFocus();
                      _typed('');
                    },
                    child: Semantics(
                      label: 'Clear',
                      button: true,
                      child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.close, size: 21)),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            if (_typing || _found == null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: IconButton.filled(
                  tooltip: 'Search with your voice',
                  style: IconButton.styleFrom(backgroundColor: l.chip, foregroundColor: l.text),
                  onPressed: _speak,
                  icon: const Icon(Icons.mic, size: 21),
                ),
              )
            else
              IconButton(
                tooltip: 'Search filters',
                onPressed: _filters,
                icon: Badge(
                  isLabelVisible: !_filter.none,
                  smallSize: 8,
                  backgroundColor: l.link,
                  child: const Icon(Icons.tune),
                ),
              ),
          ],
        ),
        body: _typing || _found == null
            ? _suggested(l)
            : CustomScrollView(slivers: [PagerSliver(_found!, empty: 'No results found')]),
      ),
    );
  }

  Widget _suggested(Look l) => ListenableBuilder(
    listenable: _app.library,
    builder: (context, _) {
      final typed = _field.text.trim().toLowerCase();
      final before = _app.library.searches.where((s) => s.toLowerCase().contains(typed)).take(typed.isEmpty ? 40 : 4);
      final rows = [
        for (final s in before) (s, true),
        if (typed.isNotEmpty)
          for (final s in _ideas)
            if (!before.contains(s)) (s, false),
      ];
      return ListView.builder(
        padding: EdgeInsets.only(bottom: 80 + MediaQuery.viewInsetsOf(context).bottom),
        itemCount: rows.length,
        itemBuilder: (_, i) {
          final (s, own) = rows[i];
          return InkWell(
            onTap: () => _go(s),
            onLongPress: !own
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: Text(s),
                      content: const Text('Remove from search history?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
                        TextButton(
                          onPressed: () {
                            Navigator.pop(d);
                            _app.library.unsearch(s);
                          },
                          child: const Text('Remove'),
                        ),
                      ],
                    ),
                  ),
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  const SizedBox(width: 16),
                  Icon(own ? Icons.history : Icons.search, size: 23, color: l.text),
                  const SizedBox(width: 22),
                  Expanded(
                    child: Text(
                      s,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: l.text),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit "$s"',
                    onPressed: () {
                      _field.value = TextEditingValue(
                        text: s,
                        selection: TextSelection.collapsed(offset: s.length),
                      );
                      _focus.requestFocus();
                      _typed(s);
                    },
                    icon: Icon(Icons.north_west, size: 19, color: l.soft),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );

  Future<void> _filters() async {
    var f = _filter;
    final to = await showSheet<SearchFilter>(
      context,
      title: 'Search filters',
      (c) => [
        StatefulBuilder(
          builder: (c, set) {
            final l = Look.of(c);
            Widget group(String title, Map<String, int> of, int now, SearchFilter Function(int) make) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: l.text),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in of.entries)
                        GestureDetector(
                          onTap: () => set(() => f = make(e.value)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: e.value == now ? l.text : l.chip,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(e.key, style: TextStyle(fontSize: 13, color: e.value == now ? l.page : l.text)),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                group('Sort by', SearchFilter.sorts, f.sort, (v) => f.copyWith(sort: v)),
                group('Type', SearchFilter.types, f.type, (v) => f.copyWith(type: v)),
                group('Upload date', SearchFilter.dates, f.date, (v) => f.copyWith(date: v)),
                group('Duration', SearchFilter.lengths, f.length, (v) => f.copyWith(length: v)),
                group('Features', const {'Any': 0, 'Live': 1}, f.live ? 1 : 0, (v) => f.copyWith(live: v == 1)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(onPressed: () => Navigator.pop(c, const SearchFilter()), child: const Text('Reset')),
                    TextButton(onPressed: () => Navigator.pop(c, f), child: const Text('Apply')),
                    const SizedBox(width: 8),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
    if (to == null || !mounted) return;
    _filter = to;
    _ask();
  }
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);
const Color _kAlarm = Color(0xFFFF3B3B);
const Color _kAmber = Color(0xFFFFB547);
const Color _kBlue = Color(0xFF7C8CFF);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

const Map<int, String> _secName = {
  1: 'Section 1: Boxit, Woking',
  2: 'Section 2: Right Bite, Under500, Diet House',
  3: 'Section 3: Hot Bun, Breakfast',
  4: 'Section 4: Eetfresh, Prept, Tacos and Burritos',
  5: 'Section 5: Pizzaro, Luca, Luca Deli',
  6: 'Section 6: Biryani Pot, Wish Spicy, Spiros',
  7: 'Section 7: Sushi Counter, Ichiban',
  8: 'Section 8: Batch Cookies, Luff Mini Donuts',
  0: 'Consumable',
};

Map<String, String> get _h => {'apikey': _sbKey, 'Content-Type': 'application/json'};

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _rangeDays = 1; // 1 = today, 7, 30
  bool _busy = false;
  String _error = '';

  // Completion for today
  final Map<String, Map<String, int>> _completion = <String, Map<String, int>>{};
  final Map<String, DateTime?> _submittedAt = <String, DateTime?>{};
  // 86
  final Map<String, int> _brandMarks = <String, int>{};
  final Map<String, String> _brandLabel = <String, String>{};
  List<Map<String, dynamic>> _events = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _stillEighty = <Map<String, dynamic>>[];
  int _marks = 0;
  int _opens = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<List<Map<String, dynamic>>> _get(String table, Map<String, String> q) async {
    final http.Response res = await http.get(_rest(table, q), headers: _h);
    if (res.statusCode != 200) throw Exception('$table ${res.statusCode}');
    return (jsonDecode(res.body) as List<dynamic>).map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final DateTime now = DateTime.now();
      final String today = _iso(now);
      final DateTime startLocal = DateTime(now.year, now.month, now.day).subtract(Duration(days: _rangeDays - 1));

      // Completion: items per group and how many are filled, plus today's submission.
      final List<Map<String, dynamic>> items = await _get('wh_items', {'select': 'grp,section_no,brand,name,soh,qty'});
      final List<Map<String, dynamic>> subs = await _get('wh_submissions', {'select': 'grp,submitted_on,created_at,payload', 'submitted_on': 'eq.$today'});
      _completion.clear();
      _submittedAt.clear();
      for (final String g in ['CK', 'WH', 'RL']) {
        final List<Map<String, dynamic>> rows = items.where((Map<String, dynamic> r) => '${r['grp']}' == g).toList();
        final int filled = rows.where((Map<String, dynamic> r) {
          final bool hasSoh = '${r['soh'] ?? ''}'.trim().isNotEmpty;
          if (g == 'RL') return hasSoh;
          return hasSoh || '${r['qty'] ?? ''}'.trim().isNotEmpty;
        }).length;
        _completion[g] = {'items': rows.length, 'filled': filled};
        final Map<String, dynamic>? s = subs.where((Map<String, dynamic> x) => '${x['grp']}' == g).isEmpty
            ? null
            : subs.firstWhere((Map<String, dynamic> x) => '${x['grp']}' == g);
        _submittedAt[g] = s == null ? null : DateTime.parse('${s['created_at']}').toLocal();
      }

      // 86 events in range.
      final List<Map<String, dynamic>> logs = await _get('wh_86_log', {
        'select': '*',
        'at': 'gte.${startLocal.toUtc().toIso8601String()}',
        'order': 'at.desc',
        'limit': '500',
      });
      _events = logs;
      _marks = logs.where((Map<String, dynamic> e) => '${e['action']}' == 'mark').length;
      _opens = logs.where((Map<String, dynamic> e) => '${e['action']}' == 'open').length;
      _brandMarks.clear();
      _brandLabel.clear();
      for (final Map<String, dynamic> e in logs) {
        if ('${e['action']}' != 'mark') continue;
        final String key = '${e['section_no']}|${e['brand']}';
        _brandMarks[key] = (_brandMarks[key] ?? 0) + 1;
        _brandLabel[key] = '${e['brand']}';
      }

      // Items still 86 right now.
      _stillEighty = await _get('wh_86', {'select': '*', 'order': 'section_no.asc,name.asc'});

      if (mounted) setState(() => _busy = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not load report: $e';
        });
      }
    }
  }

  String _summaryText() {
    final StringBuffer b = StringBuffer('*Daily report* (${_iso(DateTime.now())})\n\n');
    for (final String g in ['CK', 'WH', 'RL']) {
      final Map<String, int> c = _completion[g] ?? {'items': 0, 'filled': 0};
      final DateTime? at = _submittedAt[g];
      final String name = g == 'CK' ? 'CK Ordering' : (g == 'WH' ? 'Warehouse Ordering' : 'Running Low');
      b.writeln('*$name*: ${at == null ? 'PENDING' : 'SUBMITTED ${_hm(at)}'} (${c['filled']}/${c['items']} items filled)');
    }
    b.writeln('\n*86 today/range*: $_marks marked, $_opens reopened, ${_stillEighty.length} still 86');
    final List<String> keys = _brandMarks.keys.toList()..sort((String a, String c) => (_brandMarks[c] ?? 0).compareTo(_brandMarks[a] ?? 0));
    for (final String k in keys.take(10)) {
      b.writeln('- ${_brandLabel[k]}: ${_brandMarks[k]}');
    }
    return b.toString();
  }

  Widget _sectionTitle(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
        child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
      );

  Widget _card(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _kSurface, border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(14)),
        child: child,
      );

  Widget _pill(String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: c.withOpacity(0.15), border: Border.all(color: c), borderRadius: BorderRadius.circular(999)),
        child: Text(text, style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12)),
      );

  Widget _completionCard(String g, String title) {
    final Map<String, int> c = _completion[g] ?? {'items': 0, 'filled': 0};
    final DateTime? at = _submittedAt[g];
    final double pct = c['items'] == 0 ? 0 : c['filled']! / c['items']!;
    return _card(Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
            at == null ? _pill('Pending', _kAmber) : _pill('Submitted ${_hm(at)}', _kAccent),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: pct, minHeight: 8, backgroundColor: _kBorder, color: _kAccent),
        ),
        const SizedBox(height: 6),
        Text('${c['filled']} of ${c['items']} items filled', style: const TextStyle(color: _kMuted, fontSize: 12)),
      ],
    ));
  }

  Widget _brandBars() {
    final List<String> keys = _brandMarks.keys.toList()..sort((String a, String c) => (_brandMarks[c] ?? 0).compareTo(_brandMarks[a] ?? 0));
    if (keys.isEmpty) {
      return _card(const Text('No 86 items in this range', style: TextStyle(color: _kMuted)));
    }
    final int maxV = _brandMarks.values.reduce((int a, int b) => a > b ? a : b);
    return Column(
      children: [
        for (final String k in keys)
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(_brandLabel[k] ?? k, style: const TextStyle(fontWeight: FontWeight.w700))),
                  Text('${_brandMarks[k]}', style: const TextStyle(color: _kAlarm, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (_brandMarks[k] ?? 0) / maxV,
                  minHeight: 8,
                  backgroundColor: _kBorder,
                  color: _kAlarm,
                ),
              ),
            ],
          )),
      ],
    );
  }

  Widget _eventTile(Map<String, dynamic> e) {
    final bool marked = '${e['action']}' == 'mark';
    final DateTime at = DateTime.parse('${e['at']}').toLocal();
    final String sec = _secName[_int(e['section_no'])] ?? '';
    return _card(Row(
      children: [
        _pill(marked ? '86' : 'Opened', marked ? _kAlarm : _kAccent),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${e['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${e['brand']}  \u2022  ${sec.split(':').first}', style: const TextStyle(color: _kMuted, fontSize: 12)),
            ],
          ),
        ),
        Text(_hm(at), style: const TextStyle(color: _kMuted)),
      ],
    ));
  }

  int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kBg,
        title: const Text('Reports'),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh)),
          IconButton(
            tooltip: 'Share summary',
            onPressed: () => Share.share(_summaryText()),
            icon: const Icon(Icons.share_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          children: [
            Row(
              children: [
                for (final MapEntry<int, String> r in const [MapEntry(1, 'Today'), MapEntry(7, '7 days'), MapEntry(30, '30 days')])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(r.value),
                      selected: _rangeDays == r.key,
                      onSelected: (_) {
                        setState(() => _rangeDays = r.key);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
            if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error, style: const TextStyle(color: _kAlarm))),

            _sectionTitle('Today: submissions'),
            _completionCard('CK', 'CK Ordering'),
            _completionCard('WH', 'Warehouse Ordering'),
            _completionCard('RL', 'Daily Running Low'),

            _sectionTitle('86 by brand (${_rangeDays == 1 ? 'today' : 'last $_rangeDays days'})'),
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text('$_marks marked  \u2022  $_opens reopened  \u2022  ${_stillEighty.length} still 86',
                  style: const TextStyle(color: _kMuted)),
            ),
            _brandBars(),

            _sectionTitle('Still 86 (pending)'),
            if (_stillEighty.isEmpty)
              _card(const Text('Nothing is 86 right now', style: TextStyle(color: _kMuted)))
            else
              for (final Map<String, dynamic> x in _stillEighty)
                _card(Row(
                  children: [
                    const Icon(Icons.block, color: _kAlarm, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                    Text('${x['section']}', style: const TextStyle(color: _kMuted, fontSize: 12)),
                  ],
                )),

            _sectionTitle('86 activity'),
            if (_events.isEmpty)
              _card(const Text('No activity in this range', style: TextStyle(color: _kMuted)))
            else
              for (final Map<String, dynamic> e in _events.take(100)) _eventTile(e),
          ],
        ),
      ),
    );
  }
}

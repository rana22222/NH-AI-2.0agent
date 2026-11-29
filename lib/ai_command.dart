import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);
const Color _kAlarm = Color(0xFFFF3B3B);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';
const String _aiModel = 'gemini-3.5-flash-lite';
const String _aiKey = String.fromEnvironment('GEMINI_API_KEY');

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

String _todayIso() {
  final DateTime n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

class _Master {
  _Master({required this.name, required this.code, required this.unit, required this.sectionNo, required this.brand});
  final String name;
  final String code;
  final String unit;
  final int sectionNo;
  final String brand;
}

class AiCommandPage extends StatefulWidget {
  const AiCommandPage({super.key});

  @override
  State<AiCommandPage> createState() => _AiCommandPageState();
}

class _AiCommandPageState extends State<AiCommandPage> {
  final TextEditingController _ctrl = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();
  final List<String> _log = <String>[];
  bool _busy = false;
  bool _listening = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _speech.stop();
    super.dispose();
  }

  void _say(String s) {
    if (!mounted) return;
    setState(() => _log.insert(0, s));
  }

  Future<List<_Master>> _loadMaster() async {
    final http.Response res = await http.get(
      _rest('wh_master', {'select': 'name,code,unit,section_no,brand', 'order': 'name.asc', 'limit': '1000'}),
      headers: _h,
    );
    if (res.statusCode != 200) throw Exception('master ${res.statusCode}');
    final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
    return list.map((dynamic e) {
      final Map<String, dynamic> m = Map<String, dynamic>.from(e as Map);
      return _Master(
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        sectionNo: m['section_no'] is num ? (m['section_no'] as num).toInt() : 0,
        brand: '${m['brand'] ?? ''}',
      );
    }).toList();
  }

  _Master? _find(List<_Master> master, String name) {
    final String n = name.trim().toLowerCase();
    for (final _Master m in master) {
      if (m.name.toLowerCase() == n) return m;
    }
    for (final _Master m in master) {
      if (m.name.toLowerCase().contains(n) && n.length >= 3) return m;
    }
    return null;
  }

  Future<void> _run(String text) async {
    final String t = text.trim();
    if (t.isEmpty || _busy) return;
    _ctrl.clear();
    _say('> $t');
    if (_aiKey.isEmpty) {
      _say('AI key not found in this build.');
      return;
    }
    setState(() => _busy = true);
    try {
      final List<_Master> master = await _loadMaster();
      final String catalog = master.map((_Master m) => '${m.sectionNo}|${m.brand}|${m.name}|${m.code}|${m.unit}').join('\n');
      final String prompt =
          'You are the order assistant of an restaurant warehouse app. The user gives an instruction in Bengali or English. '
          'Convert it into actions. Allowed action types:\n'
          '- {"type":"add","list":"RL|CK|WH","name":...,"soh":"stock on hand or empty","qty":"order qty or empty","unit":"Piece|Kg|Gram|Liter|Ml|Packet|Roll|Bottle"}\n'
          '- {"type":"mark86","name":...}  (item unavailable today)\n'
          '- {"type":"unmark86","name":...}  (item available again)\n'
          '- {"type":"set_soh","list":"CK|WH|RL","name":...,"soh":"..."}\n'
          '- {"type":"set_qty","list":"CK|WH","name":...,"qty":"..."}\n'
          'RL means Daily Running Low list (stock only). CK and WH are ordering lists. "name" MUST be copied exactly from the catalog below. '
          'If the instruction does not clearly match a catalog item, return no action for it and explain in reply. '
          'Catalog format: sectionNo|brand|name|code|unit\n'
          'CATALOG:\n$catalog\n\n'
          'USER INSTRUCTION: $t\n\n'
          'Return ONLY JSON: {"actions":[...],"reply":"short reply in the same language as the user"}';
      final http.Response res = await http
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$_aiModel:generateContent'),
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': _aiKey},
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': prompt},
                  ],
                },
              ],
              'generationConfig': {'responseMimeType': 'application/json', 'temperature': 0.1, 'maxOutputTokens': 4096},
            }),
          )
          .timeout(const Duration(seconds: 120));
      if (res.statusCode != 200) throw Exception('AI ${res.statusCode}');
      final Map<String, dynamic> data = jsonDecode(res.body) as Map<String, dynamic>;
      final List<dynamic> cands = data['candidates'] as List<dynamic>? ?? <dynamic>[];
      if (cands.isEmpty) throw Exception('empty AI reply');
      final List<dynamic> parts = ((cands.first as Map)['content'] as Map)['parts'] as List<dynamic>;
      final String raw = parts.map((dynamic p) => '${(p as Map)['text'] ?? ''}').join().replaceAll(RegExp(r'```(json)?'), '').trim();
      final Map<String, dynamic> out = jsonDecode(raw) as Map<String, dynamic>;
      final String reply = '${out['reply'] ?? ''}';
      if (reply.isNotEmpty) _say(reply);
      final List<dynamic> actions = out['actions'] as List<dynamic>? ?? <dynamic>[];
      if (actions.isEmpty) _say('No action was done.');
      for (final dynamic a in actions) {
        if (a is! Map) continue;
        await _execute(Map<String, dynamic>.from(a), master);
      }
    } catch (e) {
      _say('Error: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _execute(Map<String, dynamic> a, List<_Master> master) async {
    final String type = '${a['type'] ?? ''}';
    final String name = '${a['name'] ?? ''}';
    final _Master? m = _find(master, name);
    if (m == null) {
      _say('Not found in item list: $name');
      return;
    }
    final String list = '${a['list'] ?? ''}'.isEmpty ? 'CK' : '${a['list']}';
    try {
      switch (type) {
        case 'add':
          await _addToList(list.toUpperCase() == 'RL' ? 'RL' : list.toUpperCase(), m, '${a['soh'] ?? ''}', '${a['qty'] ?? ''}', '${a['unit'] ?? ''}');
          _say('Added to ${list.toUpperCase()}: ${m.name}');
          break;
        case 'mark86':
          await _mark86(m);
          _say('Marked 86 today: ${m.name}');
          break;
        case 'unmark86':
          await _unmark86(m);
          _say('Opened (not 86 any more): ${m.name}');
          break;
        case 'set_soh':
          await _patchList(list.toUpperCase(), m.name, soh: '${a['soh'] ?? ''}');
          _say('Stock on hand set: ${m.name} = ${a['soh']}');
          break;
        case 'set_qty':
          await _patchList(list.toUpperCase(), m.name, qty: '${a['qty'] ?? ''}');
          _say('Order qty set: ${m.name} = ${a['qty']}');
          break;
        default:
          _say('Unknown action: $type');
      }
    } catch (e) {
      _say('Failed ($type ${m.name}): $e');
    }
  }

  Future<List<Map<String, dynamic>>> _getRows(String table, Map<String, String> q) async {
    final http.Response res = await http.get(_rest(table, {'select': '*', ...q}), headers: _h);
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
    return list.map((dynamic e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _addToList(String grp, _Master m, String soh, String qty, String unit) async {
    final List<Map<String, dynamic>> same = await _getRows('wh_items', {'grp': 'eq.$grp', 'name': 'eq.${m.name}'});
    final String u = unit.isEmpty ? m.unit : unit;
    if (same.isNotEmpty) {
      final Map<String, dynamic> body = {'unit': u};
      if (soh.isNotEmpty) body['soh'] = soh;
      if (qty.isNotEmpty) body['qty'] = qty;
      final http.Response r = await http.patch(
        _rest('wh_items', {'id': 'eq.${same.first['id']}'}),
        headers: _h,
        body: jsonEncode(body),
      );
      if (r.statusCode >= 300) throw Exception('HTTP ${r.statusCode}');
      return;
    }
    final http.Response r = await http.post(
      _rest('wh_items'),
      headers: _h,
      body: jsonEncode({
        'grp': grp,
        'section': m.brand,
        'section_no': m.sectionNo,
        'brand': m.brand,
        'name': m.name,
        'code': m.code,
        'unit': u,
        'soh': soh,
        'qty': qty,
      }),
    );
    if (r.statusCode >= 300) throw Exception('HTTP ${r.statusCode}');
  }

  Future<void> _patchList(String grp, String name, {String? soh, String? qty}) async {
    final List<Map<String, dynamic>> rows = await _getRows('wh_items', {'grp': 'eq.$grp', 'name': 'eq.$name'});
    if (rows.isEmpty) throw Exception('not in $grp list yet');
    final Map<String, dynamic> body = {};
    if (soh != null) body['soh'] = soh;
    if (qty != null) body['qty'] = qty;
    final http.Response r = await http.patch(
      _rest('wh_items', {'id': 'eq.${rows.first['id']}'}),
      headers: _h,
      body: jsonEncode(body),
    );
    if (r.statusCode >= 300) throw Exception('HTTP ${r.statusCode}');
  }

  Future<void> _mark86(_Master m) async {
    final List<Map<String, dynamic>> same = await _getRows('wh_86', {'name': 'eq.${m.name}', 'marked_on': 'eq.${_todayIso()}'});
    if (same.isNotEmpty) return;
    final http.Response r = await http.post(
      _rest('wh_86'),
      headers: _h,
      body: jsonEncode({
        'grp': 'ALL',
        'section': m.brand,
        'section_no': m.sectionNo,
        'name': m.name,
        'code': m.code,
        'marked_on': _todayIso(),
      }),
    );
    if (r.statusCode >= 300) throw Exception('HTTP ${r.statusCode}');
  }

  Future<void> _unmark86(_Master m) async {
    final http.Response r = await http.delete(
      _rest('wh_86', {'name': 'eq.${m.name}', 'marked_on': 'eq.${_todayIso()}'}),
      headers: _h,
    );
    if (r.statusCode >= 300) throw Exception('HTTP ${r.statusCode}');
  }

  Future<void> _listen() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final bool ok = await _speech.initialize();
    if (!ok) {
      _say('Microphone not available.');
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (stt.SpeechRecognitionResult r) {
        if (!r.finalResult) return;
        setState(() => _listening = false);
        _run(r.recognizedWords);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(backgroundColor: _kBg, title: const Text('AI assistant')),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _kSurface, border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(12)),
            child: const Text(
              'Examples:\n'
              '\u2022 "Mark Orange Tobiko as 86"\n'
              '\u2022 "Add Crabstick to Running Low, 5 kg in stock"\n'
              '\u2022 "Opened again: Nori"\n'
              '\u2022 "Biryani Pot Chicken Biryani sauce, order 10 kg"',
              style: TextStyle(color: _kMuted, fontSize: 13, height: 1.4),
            ),
          ),
          Expanded(
            child: _log.isEmpty
                ? const Center(child: Text('Type or speak an instruction', style: TextStyle(color: _kMuted)))
                : ListView.builder(
                    reverse: false,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: _log.length,
                    itemBuilder: (BuildContext c, int i) {
                      final String line = _log[i];
                      final bool isErr = line.startsWith('Error') || line.startsWith('Failed') || line.startsWith('Not found');
                      final bool isMark = line.startsWith('Marked 86');
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          line,
                          style: TextStyle(
                            color: isErr ? _kAlarm : (isMark ? _kAlarm : (line.startsWith('>') ? _kAccent : null)),
                            fontWeight: line.startsWith('>') ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                      );
                    },
                  ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _run,
                    decoration: const InputDecoration(
                      hintText: 'Type an instruction',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Speak',
                  onPressed: _busy ? null : _listen,
                  icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? _kAlarm : _kAccent),
                ),
                IconButton.filled(
                  tooltip: 'Run',
                  onPressed: _busy ? null : () => _run(_ctrl.text),
                  icon: const Icon(Icons.arrow_upward),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

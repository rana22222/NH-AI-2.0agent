import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);
const Color _kOff = Color(0xFFFFB547);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';
const String _model = 'gemini-3.5-flash-lite';
const String _aiKey = String.fromEnvironment('GEMINI_API_KEY');

const List<String> _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const List<String> _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _label(String iso) {
  final DateTime d = DateTime.parse(iso);
  return '${_wd[d.weekday - 1]} ${d.day} ${_mo[d.month - 1]} ${d.year}';
}

class RosterRow {
  RosterRow({required this.section, required this.name, required this.shift, required this.isOff});
  final String section;
  final String name;
  final String shift;
  final bool isOff;

  factory RosterRow.fromJson(Map<String, dynamic> m) => RosterRow(
        section: '${m['section'] ?? ''}',
        name: '${m['name'] ?? ''}',
        shift: '${m['shift'] ?? ''}',
        isOff: m['is_off'] == true,
      );
}

class RosterPage extends StatefulWidget {
  const RosterPage({super.key});

  @override
  State<RosterPage> createState() => _RosterPageState();
}

class _RosterPageState extends State<RosterPage> {
  String _date = _iso(DateTime.now());
  String _q = '';
  bool _offOnly = false;
  bool _busy = false;
  String _status = '';
  List<RosterRow> _rows = <RosterRow>[];
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_roster', {'select': '*', 'shift_date': 'eq.$_date', 'order': 'section.asc,name.asc'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) {
        setState(() {
          _rows = list.map((dynamic e) => RosterRow.fromJson(Map<String, dynamic>.from(e as Map))).toList();
          _status = _rows.isEmpty ? 'No roster saved for this day' : '${_rows.length} people';
        });
      }
    } catch (e) {
      _snack('Could not load roster: $e');
    }
  }

  void _shiftDay(int delta) {
    final DateTime d = DateTime.parse(_date).add(Duration(days: delta));
    setState(() => _date = _iso(d));
    _load();
  }

  Future<void> _pickPhoto() async {
    final ImageSource? src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: _kSurface,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Camera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    final XFile? p = await ImagePicker().pickImage(source: src, imageQuality: 85, maxWidth: 1800);
    if (p == null) return;
    await _readAndSave(File(p.path));
  }

  Future<void> _readAndSave(File f) async {
    if (_aiKey.isEmpty) {
      _snack('AI key not found in this build');
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Reading roster photo...';
    });
    try {
      final List<int> bytes = await f.readAsBytes();
      const String prompt =
          'This is a weekly staff roster table. Read it carefully. Output ONLY JSON: '
          '{"dates":[7 ISO dates YYYY-MM-DD for the Mon..Sun columns, year 2026],'
          '"rows":[{"section":"section header above the person (e.g. CDPS, DISPATCHER, BOXIT, SUSHI)",'
          '"name":"person name","shifts":[7 values for Mon..Sun, each either "OFF", "PH", or the time text exactly as written like "9 am - 6 pm"]}]}. '
          'Include every person row. Use the section header row that is above them. Do not invent people.';
      final http.Response res = await http
          .post(
            Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/$_model:generateContent'),
            headers: {'Content-Type': 'application/json', 'x-goog-api-key': _aiKey},
            body: jsonEncode({
              'contents': [
                {
                  'role': 'user',
                  'parts': [
                    {'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(bytes)}},
                    {'text': prompt},
                  ],
                },
              ],
              'generationConfig': {'responseMimeType': 'application/json', 'temperature': 0.1, 'maxOutputTokens': 8192},
            }),
          )
          .timeout(const Duration(seconds: 150));
      if (res.statusCode != 200) throw Exception('AI ${res.statusCode}');
      final Map<String, dynamic> data = jsonDecode(res.body) as Map<String, dynamic>;
      final List<dynamic> cands = data['candidates'] as List<dynamic>? ?? <dynamic>[];
      if (cands.isEmpty) throw Exception('empty AI reply');
      final List<dynamic> parts = ((cands.first as Map)['content'] as Map)['parts'] as List<dynamic>;
      final String raw = parts.map((dynamic p) => '${(p as Map)['text'] ?? ''}').join().replaceAll(RegExp(r'```(json)?'), '').trim();
      final Map<String, dynamic> out = jsonDecode(raw) as Map<String, dynamic>;
      final List<String> dates = (out['dates'] as List<dynamic>? ?? <dynamic>[]).map((dynamic e) => '$e').toList();
      final List<dynamic> rows = out['rows'] as List<dynamic>? ?? <dynamic>[];
      if (dates.length < 7 || rows.isEmpty) throw Exception('could not read the table');

      final List<Map<String, dynamic>> save = <Map<String, dynamic>>[];
      for (final dynamic r in rows) {
        if (r is! Map) continue;
        final String name = '${r['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final String section = '${r['section'] ?? ''}'.trim();
        final List<dynamic> shifts = r['shifts'] as List<dynamic>? ?? <dynamic>[];
        for (int i = 0; i < 7 && i < shifts.length; i++) {
          final String shift = '${shifts[i]}'.trim();
          save.add({
            'shift_date': dates[i],
            'section': section,
            'name': name,
            'shift': shift,
            'is_off': shift.toUpperCase().contains('OFF'),
          });
        }
      }
      final Uri up = Uri.https(_sbHost, '/rest/v1/wh_roster', {'on_conflict': 'shift_date,name'});
      final http.Response sr = await http.post(
        up,
        headers: {..._h, 'Prefer': 'resolution=merge-duplicates,return=minimal'},
        body: jsonEncode(save),
      );
      if (sr.statusCode >= 300) throw Exception('save ${sr.statusCode}');
      setState(() => _date = dates.first);
      _snack('Roster saved: ${save.length} shifts');
      await _load();
    } catch (e) {
      _snack('Could not read roster: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _row(RosterRow r) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: r.isOff ? const Color(0xFF2A2210) : _kSurface,
        border: Border.all(color: r.isOff ? _kOff : _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(r.section, style: const TextStyle(color: _kMuted, fontSize: 12)),
              ],
            ),
          ),
          Text(
            r.shift.isEmpty ? '-' : r.shift,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: r.isOff ? _kOff : _kAccent,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String q = _q.toLowerCase();
    final List<RosterRow> shown = _rows.where((RosterRow r) {
      if (_offOnly && !r.isOff) return false;
      if (q.isNotEmpty && !r.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
    final List<Widget> children = <Widget>[];
    String? lastSec;
    for (final RosterRow r in shown) {
      if (r.section != lastSec) {
        children.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Text(r.section, style: const TextStyle(color: _kAccent, fontWeight: FontWeight.w800)),
        ));
        lastSec = r.section;
      }
      children.add(_row(r));
    }
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kBg,
        title: const Text('Weekly roster'),
        actions: [
          IconButton(
            tooltip: 'Upload roster photo',
            onPressed: _busy ? null : _pickPhoto,
            icon: const Icon(Icons.upload_file),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                IconButton(onPressed: () => _shiftDay(-1), icon: const Icon(Icons.chevron_left)),
                Expanded(
                  child: Text(
                    _label(_date),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
                IconButton(onPressed: () => _shiftDay(1), icon: const Icon(Icons.chevron_right)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (String v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(
                hintText: 'Search person name',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Row(
            children: [
              Switch(value: _offOnly, onChanged: (bool v) => setState(() => _offOnly = v)),
              const Text('Show only off'),
              const Spacer(),
              Text(_status, style: const TextStyle(color: _kMuted, fontSize: 12)),
              const SizedBox(width: 12),
            ],
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _rows.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('No roster for this day yet', style: TextStyle(color: _kMuted)),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _busy ? null : _pickPhoto,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Upload roster photo'),
                        ),
                      ],
                    ),
                  )
                : ListView(padding: const EdgeInsets.only(bottom: 16), children: children),
          ),
        ],
      ),
    );
  }
}

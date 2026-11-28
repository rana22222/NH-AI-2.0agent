import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kBad = Color(0xFFFF6B6B);

const String _whModel = 'gemini-3.5-flash-lite';
const String _whKey = String.fromEnvironment('GEMINI_API_KEY');
const String _whPrefsKey = 'wh_sections_v2';

const List<String> _kSections = [
  'Warehouse',
  'Running Low',
  'Hot Bun',
  'Cold',
  'Biryani',
  'Pizzaro',
  'Boxit',
  'Right Bite',
  'Dessert',
];

const Map<String, String> _kSecLabel = {
  'Warehouse': 'ওয়্যার হাউস',
  'Running Low': 'রানিং লো',
  'Hot Bun': 'হট বন',
  'Cold': 'কোল্ড',
  'Biryani': 'বিরিয়ানি',
  'Pizzaro': 'পিজারো',
  'Boxit': 'বক্সিট',
  'Right Bite': 'রাইট বাইট',
  'Dessert': 'ডেজার্ট',
};

class WhItem {
  WhItem({
    required this.name,
    this.code = '',
    this.unit = '',
    this.soh,
    this.order,
    this.qty = '',
  });

  final String name;
  final String code;
  final String unit;
  final double? soh;
  final double? order;
  String qty;

  bool get out => soh != null && soh! <= 0;

  Map<String, dynamic> toJson() => {
        'name': name,
        'code': code,
        'unit': unit,
        'soh': soh,
        'order': order,
        'qty': qty,
      };

  factory WhItem.fromJson(Map<String, dynamic> m) => WhItem(
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        soh: (m['soh'] as num?)?.toDouble(),
        order: (m['order'] as num?)?.toDouble(),
        qty: '${m['qty'] ?? ''}',
      );
}

double? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse('$v'.replaceAll(',', '').trim());
}

String _fmt(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

class WarehouseOrderPage extends StatefulWidget {
  const WarehouseOrderPage({super.key});

  @override
  State<WarehouseOrderPage> createState() => _WarehouseOrderPageState();
}

class _WarehouseOrderPageState extends State<WarehouseOrderPage> {
  final List<File> _photos = <File>[];
  final stt.SpeechToText _speech = stt.SpeechToText();
  Map<String, List<WhItem>> _sections = {
    for (final String s in _kSections) s: <WhItem>[],
  };
  String _sec = 'Warehouse';
  bool _busy = false;
  bool _listening = false;
  String _status = 'সেকশন বাছুন, তারপর আইটেম যোগ করুন বা বলুন';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(_whPrefsKey);
    if (raw == null || !mounted) return;
    final Map<String, dynamic> data = jsonDecode(raw) as Map<String, dynamic>;
    setState(() {
      for (final String s in _kSections) {
        final List<dynamic>? list = data[s] as List<dynamic>?;
        if (list != null) {
          _sections[s] = list
              .map((e) => WhItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
        }
      }
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final Map<String, dynamic> data = {
      for (final MapEntry<String, List<WhItem>> e in _sections.entries)
        e.key: e.value.map((WhItem i) => i.toJson()).toList(),
    };
    await prefs.setString(_whPrefsKey, jsonEncode(data));
  }

  List<WhItem> get _current => _sections[_sec] ?? <WhItem>[];

  Future<void> _addPhoto() async {
    final ImageSource? src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: _kSurface,
      builder: (BuildContext ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('ক্যামেরা'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('গ্যালারি থেকে ছবি'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (src == null) return;
    final XFile? picked = await ImagePicker().pickImage(
      source: src,
      imageQuality: 75,
      maxWidth: 1600,
    );
    if (picked == null) return;
    setState(() => _photos.add(File(picked.path)));
  }

  Future<http.Response> _gemini(List<Map<String, dynamic>> parts, {bool json = true}) {
    return http
        .post(
          Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$_whModel:generateContent',
          ),
          headers: {
            'Content-Type': 'application/json',
            'x-goog-api-key': _whKey,
          },
          body: jsonEncode({
            'contents': [
              {'role': 'user', 'parts': parts},
            ],
            'generationConfig': {
              if (json) 'responseMimeType': 'application/json',
              'temperature': 0.1,
              'maxOutputTokens': 8192,
            },
          }),
        )
        .timeout(const Duration(seconds: 150));
  }

  String _textOf(http.Response res) {
    if (res.statusCode != 200) {
      throw Exception('AI তথ্য পাঠাতে ব্যর্থ (${res.statusCode})');
    }
    final Map<String, dynamic> data = jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> cands = data['candidates'] as List<dynamic>? ?? <dynamic>[];
    if (cands.isEmpty) return '[]';
    final List<dynamic> parts =
        ((cands.first as Map)['content'] as Map)['parts'] as List<dynamic>;
    return parts
        .map((p) => '${(p as Map)['text'] ?? ''}')
        .join()
        .replaceAll(RegExp(r'```(json)?'), '')
        .trim();
  }

  // Reads one stock-sheet photo and returns its item rows.
  Future<List<WhItem>> _readOne(File f) async {
    final List<int> bytes = await f.readAsBytes();
    const String prompt =
        'এটি একটি ওয়্যারহাউস স্টক শিট। প্রতিটি আইটেমের সারি পড়ে JSON array দাও। '
        'প্রতিটি object: {"code": কোড, "name": আইটেমের নাম, "unit": UNIT, '
        '"soh": সবচেয়ে ডানের SOH কলামের হাতে লেখা সংখ্যা, না থাকলে null, '
        '"order": ORDER কলামের সংখ্যা, না থাকলে null}। "-" বা খালি ঘরে null। শুধু JSON দাও।';
    final http.Response res = await _gemini([
      {
        'inlineData': {'mimeType': 'image/jpeg', 'data': base64Encode(bytes)},
      },
      {'text': prompt},
    ]);
    final List<dynamic> list = jsonDecode(_textOf(res)) as List<dynamic>;
    final List<WhItem> out = <WhItem>[];
    for (final dynamic e in list) {
      if (e is! Map) continue;
      final String name = '${e['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final double? order = _num(e['order']);
      out.add(WhItem(
        name: name,
        code: '${e['code'] ?? ''}'.trim(),
        unit: '${e['unit'] ?? ''}'.trim(),
        soh: _num(e['soh']),
        order: order,
        qty: order != null && order > 0 ? _fmt(order) : '',
      ));
    }
    return out;
  }

  Future<void> _readSheets() async {
    if (_photos.isEmpty) {
      _snack('আগে ছবি যোগ করুন');
      return;
    }
    if (_whKey.isEmpty) {
      _snack('AI key নেই');
      return;
    }
    setState(() => _busy = true);
    final Map<String, WhItem> byKey = <String, WhItem>{};
    try {
      for (int i = 0; i < _photos.length; i++) {
        setState(() => _status = 'ছবি ${i + 1}/${_photos.length} পড়া হচ্ছে…');
        for (final WhItem it in await _readOne(_photos[i])) {
          byKey.putIfAbsent(it.code.isNotEmpty ? it.code : it.name.toLowerCase(), () => it);
        }
      }
      final List<WhItem> list = byKey.values.toList()
        ..sort((WhItem a, WhItem b) {
          final int ao = a.out ? 0 : 1;
          final int bo = b.out ? 0 : 1;
          if (ao != bo) return ao - bo;
          return a.name.compareTo(b.name);
        });
      setState(() {
        _sections['Warehouse'] = list;
        _sec = 'Warehouse';
        _status = '${list.length}টি আইটেম পাওয়া গেছে';
      });
      await _save();
    } catch (e) {
      _snack('পড়তে সমস্যা হয়েছে: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleVoice() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    final bool ok = await _speech.initialize();
    if (!ok) {
      _snack('মাইক্রোফোন চালু হচ্ছে না');
      return;
    }
    setState(() {
      _listening = true;
      _status = 'বলুন…';
    });
    await _speech.listen(
      localeId: 'bn-BD',
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (stt.SpeechRecognitionResult r) {
        if (!r.finalResult) return;
        setState(() => _listening = false);
        _addByVoice(r.recognizedWords);
      },
    );
  }

  // Turns a spoken sentence into items with quantities and adds them to the open section.
  Future<void> _addByVoice(String text) async {
    if (text.trim().isEmpty) return;
    if (_whKey.isEmpty) {
      _snack('AI key নেই');
      return;
    }
    final String target = _sec;
    setState(() => _status = 'বুঝছি: $text');
    try {
      final http.Response res = await _gemini([
        {
          'text':
              'এই কথা থেকে আইটেম আর পরিমাণ বের করে JSON array দাও: [{"name": আইটেমের নাম, "unit": ইউনিট বা খালি, "qty": সংখ্যা হিসেবে পরিমাণ}]। কথা: $text। শুধু JSON দাও।',
        },
      ]);
      final List<dynamic> list = jsonDecode(_textOf(res)) as List<dynamic>;
      final List<WhItem> added = <WhItem>[];
      for (final dynamic e in list) {
        if (e is! Map) continue;
        final String name = '${e['name'] ?? ''}'.trim();
        if (name.isEmpty) continue;
        final double? q = _num(e['qty']);
        added.add(WhItem(
          name: name,
          unit: '${e['unit'] ?? ''}'.trim(),
          qty: q == null ? '' : _fmt(q),
        ));
      }
      if (added.isEmpty) {
        _snack('আইটেম বুঝা যায়নি');
        return;
      }
      setState(() {
        _sections[target] = [...(_sections[target] ?? <WhItem>[]), ...added];
        _status = '${added.length}টি আইটেম ${_kSecLabel[target]}-এ যোগ হয়েছে';
      });
      await _save();
    } catch (e) {
      _snack('বুঝতে সমস্যা: $e');
    }
  }

  Future<void> _shareSection() async {
    final List<WhItem> rows = _current.where((WhItem i) => i.qty.trim().isNotEmpty).toList();
    if (rows.isEmpty) {
      _snack('শেয়ার করার মতো আইটেম নেই');
      return;
    }
    final StringBuffer buf = StringBuffer('*${_kSecLabel[_sec]} order*\n');
    for (int i = 0; i < rows.length; i++) {
      buf.writeln('${i + 1}. ${rows[i].name} - ${rows[i].qty} ${rows[i].unit}');
    }
    await Share.share(buf.toString());
  }

  Future<Uint8List> _buildPdf(List<WhItem> rows) async {
    final DateTime now = DateTime.now();
    final pw.Document doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context ctx) => [
          pw.Text(
            'Order - $_sec',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Date: ${now.day}/${now.month}/${now.year}'),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Code', 'Item', 'Unit', 'Qty'],
            data: [
              for (int i = 0; i < rows.length; i++)
                ['${i + 1}', rows[i].code, rows[i].name, rows[i].unit, rows[i].qty],
            ],
          ),
        ],
      ),
    );
    return doc.save();
  }

  Future<void> _print() async {
    final List<WhItem> rows = _current.where((WhItem i) => i.qty.trim().isNotEmpty).toList();
    if (rows.isEmpty) {
      _snack('প্রিন্ট করার মতো আইটেম নেই');
      return;
    }
    await Printing.layoutPdf(onLayout: (PdfPageFormat _) => _buildPdf(rows));
  }

  Future<void> _clearSection() async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('সব মুছবেন?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('হ্যাঁ')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _sections[_sec] = <WhItem>[]);
    await _save();
  }

  Widget _row(WhItem it, int index) {
    return Container(
      key: ObjectKey(it),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _kSurface,
        border: Border.all(color: it.out ? _kBad : _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.name,
                  style: TextStyle(fontWeight: FontWeight.w600, color: it.out ? _kBad : null),
                ),
                if (it.code.isNotEmpty || it.soh != null)
                  Text(
                    '${it.code}${it.soh != null ? '  •  স্টক: ${_fmt(it.soh!)}' : ''}',
                    style: const TextStyle(color: _kMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 80,
            child: TextFormField(
              initialValue: it.qty,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: it.unit.isEmpty ? 'পিস' : it.unit,
                isDense: true,
                border: const OutlineInputBorder(),
              ),
              onChanged: (String v) {
                it.qty = v;
                _save();
              },
            ),
          ),
          IconButton(
            tooltip: 'মুছুন',
            icon: const Icon(Icons.delete_outline, color: _kMuted),
            onPressed: () {
              setState(() => _current.removeAt(index));
              _save();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<WhItem> items = _current;
    final int ready = items.where((WhItem i) => i.qty.trim().isNotEmpty).length;
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        title: const Text('ওয়্যার হাউস অর্ডার'),
        backgroundColor: _kBg,
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final String s in _kSections)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_kSecLabel[s] ?? s),
                      selected: _sec == s,
                      onSelected: (_) => setState(() => _sec = s),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _busy ? null : _addPhoto,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text('ছবি (${_photos.length})'),
                ),
                FilledButton.icon(
                  onPressed: _busy ? null : _readSheets,
                  icon: const Icon(Icons.auto_awesome),
                  label: const Text('ছবি থেকে পড়ুন'),
                ),
                FilledButton.tonalIcon(
                  onPressed: _toggleVoice,
                  icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                  label: Text(_listening ? 'শুনছি' : 'ভয়েসে যোগ'),
                ),
                IconButton(
                  tooltip: 'সব মুছুন',
                  onPressed: items.isEmpty ? null : _clearSection,
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_status, style: const TextStyle(color: _kMuted, fontSize: 12)),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? const Center(
                    child: Text('এখনো কোনো আইটেম নেই', style: TextStyle(color: _kMuted)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: items.length,
                    itemBuilder: (BuildContext c, int i) => _row(items[i], i),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text('$ready টি আইটেম তালিকায়', style: const TextStyle(color: _kMuted)),
                ),
                IconButton(
                  tooltip: 'WhatsApp / শেয়ার',
                  onPressed: items.isEmpty ? null : _shareSection,
                  icon: const Icon(Icons.share_outlined),
                ),
                FilledButton.icon(
                  onPressed: items.isEmpty ? null : _print,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('প্রিন্ট'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

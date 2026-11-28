import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kBad = Color(0xFFFF6B6B);

const String _whModel = 'gemini-3.5-flash-lite';
const String _whKey = String.fromEnvironment('GEMINI_API_KEY');
const String _whPrefsKey = 'wh_order_items_v1';

class WhItem {
  WhItem({
    required this.code,
    required this.name,
    required this.unit,
    this.soh,
    this.order,
    this.qty = '',
    this.include = true,
  });

  final String code;
  final String name;
  final String unit;
  final double? soh;
  final double? order;
  String qty;
  bool include;

  bool get out => soh != null && soh! <= 0;

  Map<String, dynamic> toJson() => {
        'code': code,
        'name': name,
        'unit': unit,
        'soh': soh,
        'order': order,
        'qty': qty,
        'include': include,
      };

  factory WhItem.fromJson(Map<String, dynamic> m) => WhItem(
        code: '${m['code'] ?? ''}',
        name: '${m['name'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        soh: (m['soh'] as num?)?.toDouble(),
        order: (m['order'] as num?)?.toDouble(),
        qty: '${m['qty'] ?? ''}',
        include: m['include'] != false,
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
  List<WhItem> _items = <WhItem>[];
  bool _busy = false;
  String _status = 'ছবি যোগ করুন, তারপর এআই দিয়ে পড়ান';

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
    final List<WhItem> list = (jsonDecode(raw) as List<dynamic>)
        .map((e) => WhItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    setState(() {
      _items = list;
      _status = '${list.length}টি আইটেম সেভ করা আছে';
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _whPrefsKey,
      jsonEncode(_items.map((e) => e.toJson()).toList()),
    );
  }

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
    try {
      final XFile? picked = await ImagePicker().pickImage(
        source: src,
        imageQuality: 75,
        maxWidth: 1600,
      );
      if (picked == null) return;
      setState(() => _photos.add(File(picked.path)));
    } catch (_) {
      _snack('ছবি নেওয়া যায়নি');
    }
  }

  // Reads one stock-sheet photo with Gemini and returns its item rows.
  Future<List<WhItem>> _readOne(File f) async {
    final List<int> bytes = await f.readAsBytes();
    const String prompt =
        'এটি একটি ওয়্যারহাউস স্টক শিট। প্রতিটি আইটেমের সারি পড়ে JSON array দাও। '
        'প্রতিটি object: {"code": কোড, "name": আইটেমের নাম, "unit": UNIT, '
        '"soh": সবচেয়ে ডানের (সর্বশেষ তারিখের) SOH কলামে হাতে লেখা সংখ্যা, না থাকলে null, '
        '"order": সর্বশেষ তারিখের ORDER কলামের সংখ্যা, না থাকলে null}। '
        '"-" বা খালি ঘর হলে null ধরো। সংখ্যা শুধু নম্বর হবে। শুধু JSON দাও।';
    final http.Response res = await http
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
              {
                'role': 'user',
                'parts': [
                  {
                    'inlineData': {
                      'mimeType': 'image/jpeg',
                      'data': base64Encode(bytes),
                    },
                  },
                  {'text': prompt},
                ],
              },
            ],
            'generationConfig': {
              'responseMimeType': 'application/json',
              'temperature': 0.1,
              'maxOutputTokens': 8192,
            },
          }),
        )
        .timeout(const Duration(seconds: 150));
    if (res.statusCode != 200) {
      throw Exception('AI তথ্য পাঠাতে ব্যর্থ (${res.statusCode})');
    }
    final Map<String, dynamic> data = jsonDecode(res.body) as Map<String, dynamic>;
    final List<dynamic> cands = data['candidates'] as List<dynamic>? ?? <dynamic>[];
    if (cands.isEmpty) return <WhItem>[];
    final List<dynamic> parts =
        ((cands.first as Map)['content'] as Map)['parts'] as List<dynamic>;
    final String text = parts
        .map((p) => '${(p as Map)['text'] ?? ''}')
        .join()
        .replaceAll(RegExp(r'```(json)?'), '')
        .trim();
    final List<dynamic> list = jsonDecode(text) as List<dynamic>;
    final List<WhItem> out = <WhItem>[];
    for (final dynamic e in list) {
      if (e is! Map) continue;
      final String name = '${e['name'] ?? ''}'.trim();
      if (name.isEmpty) continue;
      final double? soh = _num(e['soh']);
      final double? order = _num(e['order']);
      final WhItem it = WhItem(
        code: '${e['code'] ?? ''}'.trim(),
        name: name,
        unit: '${e['unit'] ?? ''}'.trim(),
        soh: soh,
        order: order,
        qty: order != null && order > 0 ? _fmt(order) : '',
      );
      it.include = it.out || it.qty.isNotEmpty;
      out.add(it);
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
        final List<WhItem> items = await _readOne(_photos[i]);
        for (final WhItem it in items) {
          final String key = it.code.isNotEmpty ? it.code : it.name.toLowerCase();
          byKey.putIfAbsent(key, () => it);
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
        _items = list;
        _status = '${list.length}টি আইটেম পাওয়া গেছে। লাল মানে শেষ হয়ে গেছে';
      });
      await _save();
    } catch (e) {
      _snack('পড়তে সমস্যা হয়েছে: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Uint8List> _buildPdf() async {
    final List<WhItem> rows =
        _items.where((WhItem i) => i.include && i.qty.trim().isNotEmpty).toList();
    final DateTime now = DateTime.now();
    final pw.Document doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context ctx) => [
          pw.Text(
            'Warehouse Order',
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text('Date: ${now.day}/${now.month}/${now.year}'),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Code', 'Item', 'Unit', 'Qty'],
            data: [
              for (int i = 0; i < rows.length; i++)
                [
                  '${i + 1}',
                  rows[i].code,
                  rows[i].name,
                  rows[i].unit,
                  rows[i].qty,
                ],
            ],
          ),
        ],
      ),
    );
    return doc.save();
  }

  Future<void> _print() async {
    final bool any = _items.any((WhItem i) => i.include && i.qty.trim().isNotEmpty);
    if (!any) {
      _snack('প্রিন্ট করার মতো আইটেম নেই');
      return;
    }
    await Printing.layoutPdf(onLayout: (PdfPageFormat _) => _buildPdf());
  }

  Widget _row(WhItem it) {
    return Container(
      key: ValueKey<String>('${it.code}|${it.name}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: _kSurface,
        border: Border.all(color: it.out ? _kBad : _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Checkbox(
            value: it.include,
            onChanged: (bool? v) {
              setState(() => it.include = v ?? false);
              _save();
            },
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: it.out ? _kBad : null,
                  ),
                ),
                Text(
                  '${it.code}  •  স্টক: ${it.soh == null ? '?' : _fmt(it.soh!)} ${it.unit}',
                  style: const TextStyle(color: _kMuted, fontSize: 12),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 84,
            child: TextFormField(
              initialValue: it.qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'পিস',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (String v) {
                it.qty = v;
                _save();
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final int included = _items.where((WhItem i) => i.include).length;
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        title: const Text('ওয়্যার হাউস অর্ডার'),
        backgroundColor: _kBg,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _addPhoto,
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: Text('ছবি যোগ (${_photos.length})'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _readSheets,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome),
                    label: const Text('এআই দিয়ে পড়ুন'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_status, style: const TextStyle(color: _kMuted, fontSize: 12)),
            ),
          ),
          Expanded(
            child: _items.isEmpty
                ? const Center(
                    child: Text('এখনো কোনো আইটেম নেই', style: TextStyle(color: _kMuted)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    itemCount: _items.length,
                    itemBuilder: (BuildContext c, int i) => _row(_items[i]),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$included টি আইটেম প্রিন্টে যাবে',
                    style: const TextStyle(color: _kMuted),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _items.isEmpty ? null : _print,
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

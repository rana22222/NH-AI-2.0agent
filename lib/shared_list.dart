import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

const List<String> _kShSections = [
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

const Map<String, String> _kShLabel = {
  'Warehouse': 'ওয়্যার হাউস',
  'Running Low': 'রানিং লো',
  'Hot Bun': 'হট বান',
  'Cold': 'কোল্ড',
  'Biryani': 'বিরিয়ানি',
  'Pizzaro': 'পিজারো',
  'Boxit': 'বক্সিট',
  'Right Bite': 'রাইট বাইট',
  'Dessert': 'ডেজার্ট',
};

// App section -> section name used in the master item table.
const Map<String, String> _kMasterOf = {
  'Hot Bun': 'Hot Bun',
  'Cold': 'Cold',
  'Biryani': 'Biryani',
  'Pizzaro': 'Pizzaro',
  'Boxit': 'Boxit',
  'Right Bite': 'Right Bite',
  'Dessert': 'Luff',
};

const List<String> _kUnits = [
  'পিস',
  'কেজি',
  'গ্রাম',
  'লিটার',
  'মিলি',
  'প্যাকেট',
  'রোল',
  'বোতল',
];

String _unitFromMaster(String u) {
  switch (u.toUpperCase()) {
    case 'KG':
      return 'কেজি';
    case 'LTR':
      return 'লিটার';
    case 'PKT':
      return 'প্যাকেট';
    case 'ROLL':
      return 'রোল';
    case 'BTL':
      return 'বোতল';
    default:
      return 'পিস';
  }
}

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) =>
    Uri.https(_sbHost, '/rest/v1/$table', query);

class ShItem {
  ShItem({required this.id, required this.section, required this.name, required this.code, required this.unit, required this.qty});
  final String id;
  final String section;
  final String name;
  final String code;
  String unit;
  String qty;

  factory ShItem.fromJson(Map<String, dynamic> m) => ShItem(
        id: '${m['id']}',
        section: '${m['section'] ?? ''}',
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        qty: '${m['qty'] ?? ''}',
      );
}

class MItem {
  MItem({required this.name, required this.code, required this.unit, required this.section});
  final String name;
  final String code;
  final String unit;
  final String section;

  factory MItem.fromJson(Map<String, dynamic> m) => MItem(
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        section: '${m['section'] ?? ''}',
      );
}

class SharedListPage extends StatefulWidget {
  const SharedListPage({super.key});

  @override
  State<SharedListPage> createState() => _SharedListPageState();
}

class _SharedListPageState extends State<SharedListPage> {
  List<ShItem> _items = <ShItem>[];
  List<MItem> _master = <MItem>[];
  String? _sec;
  String _q = '';
  bool _masterBusy = false;
  String _status = 'লোড হচ্ছে…';
  Timer? _timer;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadItems();
    // Refresh every 15 seconds so other phones' changes appear here.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _loadItems());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _loadItems() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_items', {'select': '*', 'order': 'section.asc,name.asc'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _items = list.map((e) => ShItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
        _status = 'মোট ${_items.length}টি আইটেম • প্রতি ১৫ সেকেন্ডে নতুন';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'লোড হয়নি: $e');
    }
  }

  Future<void> _loadMaster(String sec) async {
    setState(() {
      _masterBusy = true;
      _master = <MItem>[];
    });
    try {
      final String? ms = _kMasterOf[sec];
      final Map<String, String> q = {'select': 'name,code,unit,section', 'order': 'name.asc', 'limit': '1000'};
      if (ms != null) q['section'] = 'eq.$ms';
      final http.Response res = await http.get(_rest('wh_master', q), headers: _h);
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _master = list.map((e) => MItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      });
    } catch (e) {
      _snack('মাস্টার তালিকা আনতে সমস্যা: $e');
    } finally {
      if (mounted) setState(() => _masterBusy = false);
    }
  }

  void _selectSection(String s) {
    setState(() {
      _sec = s;
      _q = '';
      _searchCtrl.clear();
    });
    _loadMaster(s);
  }

  Future<void> _saveItem(String section, String name, String code, String unit, String qty) async {
    final List<ShItem> same = _items.where((ShItem i) => i.section == section && i.name == name).toList();
    try {
      late final http.Response res;
      if (same.isNotEmpty) {
        res = await http.patch(
          _rest('wh_items', {'id': 'eq.${same.first.id}'}),
          headers: _h,
          body: jsonEncode({'qty': qty, 'unit': unit, 'updated_at': DateTime.now().toUtc().toIso8601String()}),
        );
      } else {
        res = await http.post(
          _rest('wh_items'),
          headers: _h,
          body: jsonEncode({'section': section, 'name': name, 'code': code, 'unit': unit, 'qty': qty}),
        );
      }
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('যোগ হয়েছে');
      await _loadItems();
    } catch (e) {
      _snack('যোগ হয়নি: $e');
    }
  }

  Future<void> _patch(ShItem it, {String? qty, String? unit}) async {
    final Map<String, dynamic> body = {};
    if (qty != null) body['qty'] = qty;
    if (unit != null) body['unit'] = unit;
    try {
      final http.Response res = await http.patch(
        _rest('wh_items', {'id': 'eq.${it.id}'}),
        headers: _h,
        body: jsonEncode(body),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('সংরক্ষণ হয়নি: $e');
    }
  }

  Future<void> _delete(ShItem it) async {
    setState(() => _items.remove(it));
    try {
      final http.Response res = await http.delete(_rest('wh_items', {'id': 'eq.${it.id}'}), headers: _h);
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('মুছতে সমস্যা: $e');
      await _loadItems();
    }
  }

  // Asks for quantity and unit, then saves the item into the open section.
  Future<void> _pickMaster(MItem m) async {
    final String sec = _sec!;
    final TextEditingController qtyCtrl = TextEditingController();
    String unit = _unitFromMaster(m.unit);
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx2, StateSetter setD) => AlertDialog(
          title: Text(m.name),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: qtyCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'পরিমাণ'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: unit,
                decoration: const InputDecoration(labelText: 'একক'),
                items: [
                  for (final String u in _kUnits) DropdownMenuItem<String>(value: u, child: Text(u)),
                ],
                onChanged: (String? v) => setD(() => unit = v ?? unit),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('যোগ')),
          ],
        ),
      ),
    );
    final String qty = qtyCtrl.text.trim();
    if (ok != true || qty.isEmpty) return;
    await _saveItem(sec, m.name, m.code, unit, qty);
  }

  void _copyForGroup() {
    final List<ShItem> rows = _items.where((ShItem i) => i.qty.trim().isNotEmpty).toList();
    if (rows.isEmpty) {
      _snack('কপি করার মতো আইটেম নেই');
      return;
    }
    final StringBuffer buf = StringBuffer();
    String? last;
    for (final ShItem r in rows) {
      if (r.section != last) {
        buf.writeln('*${_kShLabel[r.section] ?? r.section}*');
        last = r.section;
      }
      buf.writeln('- ${r.name} : ${r.qty} ${r.unit}');
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    _snack('কপি হয়েছে, গ্রুপে পেস্ট করুন');
  }

  Widget _mainList() {
    if (_items.isEmpty) {
      return const Center(
        child: Text('এখনো কোনো আইটেম যোগ হয়নি', style: TextStyle(color: _kMuted)),
      );
    }
    final List<Widget> rows = <Widget>[];
    String? last;
    for (final ShItem it in _items) {
      if (it.section != last) {
        rows.add(Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Text(
            _kShLabel[it.section] ?? it.section,
            style: const TextStyle(color: _kAccent, fontWeight: FontWeight.w700),
          ),
        ));
        last = it.section;
      }
      rows.add(_itemRow(it));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), children: rows);
  }

  Widget _itemRow(ShItem it) {
    return Container(
      key: ValueKey<String>(it.id),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _kSurface,
        border: Border.all(color: _kBorder),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(it.name, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
          SizedBox(
            width: 70,
            child: TextFormField(
              initialValue: it.qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'পরিমাণ', isDense: true, border: OutlineInputBorder()),
              onFieldSubmitted: (String v) {
                it.qty = v;
                _patch(it, qty: v);
              },
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 96,
            child: DropdownButtonFormField<String>(
              initialValue: _kUnits.contains(it.unit) ? it.unit : null,
              isDense: true,
              decoration: const InputDecoration(labelText: 'একক', isDense: true, border: OutlineInputBorder()),
              items: [
                for (final String u in _kUnits) DropdownMenuItem<String>(value: u, child: Text(u)),
              ],
              onChanged: (String? v) {
                if (v == null) return;
                setState(() => it.unit = v);
                _patch(it, unit: v);
              },
            ),
          ),
          IconButton(
            tooltip: 'মুছুন',
            icon: const Icon(Icons.delete_outline, color: _kMuted),
            onPressed: () => _delete(it),
          ),
        ],
      ),
    );
  }

  Widget _sectionPanel() {
    final String q = _q.toLowerCase();
    final List<MItem> shown = _master.where((MItem m) => q.isEmpty || m.name.toLowerCase().contains(q)).toList();
    return Container(
      height: 330,
      decoration: const BoxDecoration(
        color: _kSurface,
        border: Border(top: BorderSide(color: _kBorder)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${_kShLabel[_sec] ?? _sec} • ${shown.length}টি',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  tooltip: 'বন্ধ',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _sec = null),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (String v) => setState(() => _q = v.trim()),
              decoration: const InputDecoration(
                hintText: 'আইটেমের নাম লিখুন বা স্ক্রোল করুন',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          if (_masterBusy) const LinearProgressIndicator(),
          Expanded(
            child: shown.isEmpty
                ? const Center(child: Text('কিছু পাওয়া যায়নি', style: TextStyle(color: _kMuted)))
                : ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (BuildContext c, int i) {
                      final MItem m = shown[i];
                      return ListTile(
                        dense: true,
                        title: Text(m.name),
                        subtitle: Text(
                          '${m.code.isEmpty ? '' : '${m.code} • '}${m.section}',
                          style: const TextStyle(color: _kMuted, fontSize: 12),
                        ),
                        trailing: const Icon(Icons.add_circle_outline, color: _kAccent),
                        onTap: () => _pickMaster(m),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        title: const Text('শেয়ার্ড মূল পেজ'),
        backgroundColor: _kBg,
        actions: [
          IconButton(tooltip: 'তাজা করুন', onPressed: _loadItems, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: [
                for (final String s in _kShSections)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(_kShLabel[s] ?? s),
                      selected: _sec == s,
                      onSelected: (_) => _selectSection(s),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(_status, style: const TextStyle(color: _kMuted, fontSize: 12)),
                ),
                FilledButton.icon(
                  onPressed: _copyForGroup,
                  icon: const Icon(Icons.copy),
                  label: const Text('গ্রুপের জন্য কপি'),
                ),
              ],
            ),
          ),
          Expanded(child: _mainList()),
          if (_sec != null) _sectionPanel(),
        ],
      ),
    );
  }
}

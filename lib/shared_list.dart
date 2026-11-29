import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);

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

Map<String, String> get _sbHeaders => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

class ShItem {
  ShItem({required this.id, required this.name, required this.qty});
  final String id;
  final String name;
  String qty;

  factory ShItem.fromJson(Map<String, dynamic> m) => ShItem(
        id: '${m['id']}',
        name: '${m['name'] ?? ''}',
        qty: '${m['qty'] ?? ''}',
      );
}

class SharedListPage extends StatefulWidget {
  const SharedListPage({super.key});

  @override
  State<SharedListPage> createState() => _SharedListPageState();
}

class _SharedListPageState extends State<SharedListPage> {
  String _sec = 'Warehouse';
  List<ShItem> _items = <ShItem>[];
  bool _loading = false;
  String _status = 'লোড হচ্ছে…';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Refresh every 15 seconds so other phones' changes appear here.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Uri _uri({Map<String, String>? query, String? id}) => Uri.https(
        _sbHost,
        '/rest/v1/wh_items',
        {
          if (id != null) 'id': 'eq.$id',
          ...?query,
        },
      );

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final http.Response res = await http.get(
        _uri(query: {'section': 'eq.$_sec', 'select': '*', 'order': 'name.asc'}),
        headers: _sbHeaders,
      );
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _items = list
            .map((e) => ShItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        _status = '${_items.length}টি আইটেম • প্রতি ১৫ সেকেন্ডে নতুন তথ্য';
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'লোড হয়নি: $e');
    } finally {
      _loading = false;
    }
  }

  // Search the master item list (all sections) and add the chosen item to this section.
  Future<void> _searchMaster() async {
    final Map<String, dynamic>? picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _kSurface,
      builder: (BuildContext ctx) => const _MasterSearchSheet(),
    );
    if (picked == null) return;

    final TextEditingController qtyCtrl = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('${picked['name']}'),
        content: TextField(
          controller: qtyCtrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: '${picked['unit'] ?? ''} পরিমাণ'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('যোগ')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final http.Response res = await http.post(
        _uri(),
        headers: _sbHeaders,
        body: jsonEncode({
          'section': _sec,
          'name': picked['name'],
          'code': picked['code'] ?? '',
          'unit': picked['unit'] ?? '',
          'qty': qtyCtrl.text.trim(),
        }),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('যোগ হয়েছে');
      await _load();
    } catch (e) {
      _snack('যোগ হয়নি: $e');
    }
  }

  Future<void> _add() async {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController qtyCtrl = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text('${_kShLabel[_sec] ?? _sec}-এ আইটেম যোগ'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'আইটেমের নাম'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: qtyCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'পিস / স্টক'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('বাতিল')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('যোগ')),
        ],
      ),
    );
    final String name = nameCtrl.text.trim();
    final String qty = qtyCtrl.text.trim();
    if (ok != true || name.isEmpty) return;
    try {
      final http.Response res = await http.post(
        _uri(),
        headers: _sbHeaders,
        body: jsonEncode({'section': _sec, 'name': name, 'qty': qty}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('যোগ হয়েছে');
      await _load();
    } catch (e) {
      _snack('যোগ হয়নি: $e');
    }
  }

  Future<void> _saveQty(ShItem it, String value) async {
    it.qty = value;
    try {
      final http.Response res = await http.patch(
        _uri(id: it.id),
        headers: _sbHeaders,
        body: jsonEncode({'qty': value, 'updated_at': DateTime.now().toUtc().toIso8601String()}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('সংরক্ষণ হয়নি: $e');
    }
  }

  Future<void> _delete(ShItem it) async {
    setState(() => _items.remove(it));
    try {
      final http.Response res = await http.delete(_uri(id: it.id), headers: _sbHeaders);
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('মুছতে সমস্যা: $e');
      await _load();
    }
  }

  void _copyForGroup() {
    final List<ShItem> rows = _items.where((ShItem i) => i.qty.trim().isNotEmpty).toList();
    if (rows.isEmpty) {
      _snack('কপি করার মতো আইটেম নেই');
      return;
    }
    final StringBuffer buf = StringBuffer('*${_kShLabel[_sec] ?? _sec} order*\n');
    for (int i = 0; i < rows.length; i++) {
      buf.writeln('${i + 1}. ${rows[i].name} - ${rows[i].qty}');
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    _snack('কপি হয়েছে, গ্রুপে পেস্ট করুন');
  }

  Widget _row(ShItem it) {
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
            width: 84,
            child: TextFormField(
              initialValue: it.qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'পিস',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onFieldSubmitted: (String v) => _saveQty(it, v),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        title: const Text('শেয়ার্ড মূল তালিকা'),
        backgroundColor: _kBg,
        actions: [
          IconButton(
            tooltip: 'তাজা করুন',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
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
                      onSelected: (_) {
                        setState(() {
                          _sec = s;
                          _items = <ShItem>[];
                        });
                        _load();
                      },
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
                FilledButton.tonalIcon(
                  onPressed: _searchMaster,
                  icon: const Icon(Icons.manage_search),
                  label: const Text('মাস্টার থেকে খুঁজুন'),
                ),
                OutlinedButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add),
                  label: const Text('নতুন নাম'),
                ),
                FilledButton.icon(
                  onPressed: _copyForGroup,
                  icon: const Icon(Icons.copy),
                  label: const Text('গ্রুপের জন্য কপি'),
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
            child: _items.isEmpty
                ? const Center(
                    child: Text('এখনো কোনো আইটেম নেই', style: TextStyle(color: _kMuted)),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: _items.length,
                    itemBuilder: (BuildContext c, int i) => _row(_items[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _MasterSearchSheet extends StatefulWidget {
  const _MasterSearchSheet();

  @override
  State<_MasterSearchSheet> createState() => _MasterSearchSheetState();
}

class _MasterSearchSheetState extends State<_MasterSearchSheet> {
  final TextEditingController _ctrl = TextEditingController();
  List<Map<String, dynamic>> _results = <Map<String, dynamic>>[];
  bool _busy = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v.trim()));
  }

  Future<void> _search(String q) async {
    if (q.length < 2) {
      if (mounted) setState(() => _results = <Map<String, dynamic>>[]);
      return;
    }
    if (mounted) setState(() => _busy = true);
    try {
      final http.Response res = await http.get(
        Uri.https(_sbHost, '/rest/v1/wh_master', {
          'name': 'ilike.*$q*',
          'select': 'section,brand,code,name,unit',
          'order': 'name.asc',
          'limit': '40',
        }),
        headers: _sbHeaders,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) {
        setState(() {
          _results = list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
        });
      }
    } catch (_) {
      if (mounted) setState(() => _results = <Map<String, dynamic>>[]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: 480,
          child: Column(
            children: [
              TextField(
                controller: _ctrl,
                autofocus: true,
                onChanged: _onChanged,
                decoration: const InputDecoration(
                  hintText: 'আইটেমের নাম লিখুন (কমপক্ষে ২ অক্ষর)',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              if (_busy) const LinearProgressIndicator(),
              Expanded(
                child: ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (BuildContext c, int i) {
                    final Map<String, dynamic> r = _results[i];
                    return ListTile(
                      dense: true,
                      title: Text('${r['name']}'),
                      subtitle: Text(
                        '${r['brand'] ?? ''} • ${r['section'] ?? ''}${(r['code'] ?? '').toString().isEmpty ? '' : ' • ${r['code']}'}',
                        style: const TextStyle(color: _kMuted, fontSize: 12),
                      ),
                      onTap: () => Navigator.pop(context, r),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

const List<String> _units = ['Piece', 'Kg', 'Gram', 'Liter', 'Ml', 'Packet', 'Roll', 'Bottle'];

const Map<String, String> _titles = {
  'CK': 'CK Ordering',
  'WH': 'Warehouse Ordering',
  'RL': 'Daily Running Low Items',
  'INV': 'Invoice',
  'DINV': 'Daily Invoice',
};

const Map<String, List<String>> _groupSections = {
  'CK': ['Hot Bun', 'Cold', 'Biryani', 'Pizzaro', 'Boxit', 'Right Bite', 'Luff', 'Sushi'],
  'WH': ['Dispatch', 'Consumable', 'Japang', 'Spiros', 'Luca', 'Luca Deli', 'Batch Cookies', 'Breakfast', 'U500'],
};

String _secLabel(String s) => s == 'Luff' ? 'Dessert (Luff)' : s;

String _unitOf(String master) {
  switch (master.toUpperCase()) {
    case 'KG':
      return 'Kg';
    case 'LTR':
      return 'Liter';
    case 'PKT':
      return 'Packet';
    case 'ROLL':
      return 'Roll';
    case 'BTL':
      return 'Bottle';
    default:
      return 'Piece';
  }
}

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

class ShItem {
  ShItem({required this.id, required this.grp, required this.section, required this.name, required this.code, required this.unit, required this.qty});
  final String id;
  final String grp;
  final String section;
  final String name;
  final String code;
  String unit;
  String qty;

  factory ShItem.fromJson(Map<String, dynamic> m) => ShItem(
        id: '${m['id']}',
        grp: '${m['grp'] ?? ''}',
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
  String _page = 'CK';
  String? _open;
  String _q = '';
  int _tab = 0;
  List<ShItem> _items = <ShItem>[];
  List<MItem> _master = <MItem>[];
  Timer? _timer;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadMaster();
    _loadItems();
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

  Future<void> _loadMaster() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_master', {'select': 'name,code,unit,section', 'order': 'name.asc', 'limit': '1000'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) {
        setState(() => _master = list.map((e) => MItem.fromJson(Map<String, dynamic>.from(e as Map))).toList());
      }
    } catch (e) {
      _snack('Could not load item list: $e');
    }
  }

  Future<void> _loadItems() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_items', {'select': '*', 'order': 'section.asc,name.asc'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) {
        setState(() => _items = list.map((e) => ShItem.fromJson(Map<String, dynamic>.from(e as Map))).toList());
      }
    } catch (e) {
      _snack('Could not load orders: $e');
    }
  }

  // The group key used for the order list on the current page.
  String get _grp => _page;

  List<MItem> _itemsForCurrentPage() {
    if (_page == 'RL') return _master;
    final List<String> secs = _groupSections[_page] ?? <String>[];
    return _master.where((MItem m) => secs.contains(m.section)).toList();
  }

  Future<void> _saveItem(MItem m, String unit, String qty) async {
    final ShItem? same = _items.where((ShItem i) => i.grp == _grp && i.section == m.section && i.name == m.name).isEmpty
        ? null
        : _items.firstWhere((ShItem i) => i.grp == _grp && i.section == m.section && i.name == m.name);
    try {
      late final http.Response res;
      if (same != null) {
        res = await http.patch(
          _rest('wh_items', {'id': 'eq.${same.id}'}),
          headers: _h,
          body: jsonEncode({'qty': qty, 'unit': unit, 'updated_at': DateTime.now().toUtc().toIso8601String()}),
        );
      } else {
        res = await http.post(
          _rest('wh_items'),
          headers: _h,
          body: jsonEncode({'grp': _grp, 'section': m.section, 'name': m.name, 'code': m.code, 'unit': unit, 'qty': qty}),
        );
      }
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Added to order');
      await _loadItems();
    } catch (e) {
      _snack('Could not save: $e');
    }
  }

  Future<void> _pickMaster(MItem m) async {
    final TextEditingController qtyCtrl = TextEditingController();
    String unit = _unitOf(m.unit);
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
                decoration: const InputDecoration(labelText: 'Quantity'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: unit,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: [for (final String u in _units) DropdownMenuItem<String>(value: u, child: Text(u))],
                onChanged: (String? v) => setD(() => unit = v ?? unit),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    final String qty = qtyCtrl.text.trim();
    if (ok != true || qty.isEmpty) return;
    await _saveItem(m, unit, qty);
  }

  Future<void> _patch(ShItem it, {String? qty, String? unit}) async {
    final Map<String, dynamic> body = {};
    if (qty != null) body['qty'] = qty;
    if (unit != null) body['unit'] = unit;
    try {
      final http.Response res = await http.patch(_rest('wh_items', {'id': 'eq.${it.id}'}), headers: _h, body: jsonEncode(body));
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('Could not update: $e');
    }
  }

  Future<void> _delete(ShItem it) async {
    setState(() => _items.remove(it));
    try {
      final http.Response res = await http.delete(_rest('wh_items', {'id': 'eq.${it.id}'}), headers: _h);
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('Could not delete: $e');
      await _loadItems();
    }
  }

  List<ShItem> get _orderRows => _items.where((ShItem i) => i.grp == _grp).toList();

  Future<void> _share() async {
    final List<ShItem> rows = _orderRows.where((ShItem i) => i.qty.trim().isNotEmpty).toList();
    if (rows.isEmpty) {
      _snack('Nothing to share yet');
      return;
    }
    final StringBuffer buf = StringBuffer('*${_titles[_page]}*\n');
    String? last;
    for (final ShItem r in rows) {
      if (r.section != last) {
        buf.writeln('\n*${_secLabel(r.section)}*');
        last = r.section;
      }
      buf.writeln('- ${r.name}: ${r.qty} ${r.unit}');
    }
    await Share.share(buf.toString());
  }

  Widget _itemTile(MItem m) {
    return ListTile(
      dense: true,
      title: Text(m.name),
      subtitle: Text(
        '${m.code.isEmpty ? '' : '${m.code} • '}${_secLabel(m.section)}',
        style: const TextStyle(color: _kMuted, fontSize: 12),
      ),
      trailing: const Icon(Icons.add_circle_outline, color: _kAccent),
      onTap: () => _pickMaster(m),
    );
  }

  Widget _itemsTab() {
    final String q = _q.toLowerCase();
    final List<MItem> all = _itemsForCurrentPage();
    if (q.isNotEmpty || _page == 'RL') {
      final List<MItem> hits = all.where((MItem m) => q.isEmpty || m.name.toLowerCase().contains(q)).take(200).toList();
      return ListView(
        children: [
          if (hits.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No items found', style: TextStyle(color: _kMuted))),
            ),
          for (final MItem m in hits) _itemTile(m),
        ],
      );
    }
    final List<String> secs = _groupSections[_page] ?? <String>[];
    return ListView(
      children: [
        for (final String s in secs)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () => setState(() => _open = _open == s ? null : s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  color: _kSurface,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_secLabel(s)}  (${all.where((MItem m) => m.section == s).length})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(_open == s ? Icons.expand_less : Icons.expand_more),
                    ],
                  ),
                ),
              ),
              if (_open == s)
                for (final MItem m in all.where((MItem m) => m.section == s)) _itemTile(m),
              const Divider(height: 1, color: _kBorder),
            ],
          ),
      ],
    );
  }

  Widget _orderTab() {
    final List<ShItem> rows = _orderRows;
    if (rows.isEmpty) {
      return const Center(child: Text('No items in the order yet', style: TextStyle(color: _kMuted)));
    }
    final List<Widget> out = <Widget>[];
    String? last;
    for (final ShItem it in rows) {
      if (it.section != last) {
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
          child: Text(_secLabel(it.section), style: const TextStyle(color: _kAccent, fontWeight: FontWeight.w700)),
        ));
        last = it.section;
      }
      out.add(Container(
        key: ValueKey<String>(it.id),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: _kSurface, border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Expanded(child: Text(it.name, style: const TextStyle(fontWeight: FontWeight.w600))),
            SizedBox(
              width: 70,
              child: TextFormField(
                initialValue: it.qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Qty', isDense: true, border: OutlineInputBorder()),
                onFieldSubmitted: (String v) {
                  it.qty = v;
                  _patch(it, qty: v);
                },
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 100,
              child: DropdownButtonFormField<String>(
                initialValue: _units.contains(it.unit) ? it.unit : null,
                isDense: true,
                decoration: const InputDecoration(labelText: 'Unit', isDense: true, border: OutlineInputBorder()),
                items: [for (final String u in _units) DropdownMenuItem<String>(value: u, child: Text(u))],
                onChanged: (String? v) {
                  if (v == null) return;
                  setState(() => it.unit = v);
                  _patch(it, unit: v);
                },
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.delete_outline, color: _kMuted),
              onPressed: () => _delete(it),
            ),
          ],
        ),
      ));
    }
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: out);
  }

  Widget _groupBody() {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: 'Items'), Tab(text: 'Order')]),
          Expanded(
            child: TabBarView(
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (String v) => setState(() => _q = v.trim()),
                        decoration: const InputDecoration(
                          hintText: 'Search item name',
                          prefixIcon: Icon(Icons.search),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    Expanded(child: _itemsTab()),
                  ],
                ),
                _orderTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoBody(String text) {
    return Center(child: Text(text, style: const TextStyle(color: _kMuted)));
  }

  @override
  Widget build(BuildContext context) {
    final bool isGroup = _page == 'CK' || _page == 'WH' || _page == 'RL';
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kBg,
        leading: Builder(
          builder: (BuildContext c) => IconButton(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Menu',
            onPressed: () => Scaffold.of(c).openDrawer(),
          ),
        ),
        title: Text(_titles[_page] ?? ''),
        actions: [
          if (isGroup)
            IconButton(tooltip: 'Share order', icon: const Icon(Icons.share_outlined), onPressed: _share),
        ],
      ),
      drawer: Drawer(
        backgroundColor: _kSurface,
        child: SafeArea(
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text('Menu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              for (final String k in ['CK', 'WH', 'RL', 'INV', 'DINV'])
                ListTile(
                  selected: _page == k,
                  selectedColor: _kAccent,
                  title: Text(_titles[k] ?? k),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _page = k;
                      _open = null;
                      _q = '';
                      _searchCtrl.clear();
                    });
                  },
                ),
            ],
          ),
        ),
      ),
      body: isGroup
          ? _groupBody()
          : _infoBody('Coming soon'),
    );
  }
}

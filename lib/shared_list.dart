import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);
const Color _kBad = Color(0xFFFF6B6B);
const Color _kAlarm = Color(0xFFFF3B3B);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

const List<String> _units = ['Piece', 'Kg', 'Gram', 'Liter', 'Ml', 'Packet', 'Roll', 'Bottle'];
const List<String> _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

const Map<String, String> _titles = {
  'CK': 'CK Order',
  'WH': 'Warehouse Order',
  'RL': 'Running Low',
  '86': '86 Items',
  'INV': 'Invoice',
  'DINV': 'Daily Invoice',
};

const List<int> _sectionOrder = [1, 2, 3, 4, 5, 6, 7, 8];
const Map<int, String> _sectionLabel = {
  1: 'Section 1: Boxit, Wako',
  2: 'Section 2: Right Bit, Under500, Daite House',
  3: 'Section 3: Hotbun, Breakfast',
  4: 'Section 4: Eetfresh, Prept, Tacos and Burritos',
  5: 'Section 5: Pizzaro, Luca, Luca Dil',
  6: 'Section 6: Biryani Pot, Wish Spicy, Spiro',
  7: 'Section 7: Sushi Counter, Ichiban',
  8: 'Section 8: Batch Cookies, Luff Mini Donuts',
};

String _displayBrand(String value) {
  switch (value.trim().toLowerCase()) {
    case 'woking': return 'Wako';
    case 'right bite': return 'Right Bit';
    case 'diet house': return 'Daite House';
    case 'hot bun': return 'Hotbun';
    case 'spiros': return 'Spiro';
    case 'luca deli': return 'Luca Dil';
    case 'luff mini donuts': return 'Luff Mini Donut';
    default: return value;
  }
}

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

String _todayIso() {
  final DateTime n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-${n.month.toString().padLeft(2, '0')}-${n.day.toString().padLeft(2, '0')}';
}

String _todayWeekday() => _weekdays[DateTime.now().weekday - 1];

String _format86Timestamp(DateTime value) {
  final DateTime t = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}/${two(t.month)}/${t.year} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String _format86Elapsed(Duration value) {
  final Duration d = value.isNegative ? Duration.zero : value;
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.inDays}d ${two(d.inHours % 24)}h ${two(d.inMinutes % 60)}m ${two(d.inSeconds % 60)}s';
}

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

class ShItem {
  ShItem({
    required this.id,
    required this.grp,
    required this.sectionNo,
    required this.brand,
    required this.name,
    required this.code,
    required this.unit,
    required this.soh,
    required this.qty,
  });
  final String id;
  final String grp;
  final int sectionNo;
  final String brand;
  final String name;
  final String code;
  String unit;
  String soh;
  String qty;

  factory ShItem.fromJson(Map<String, dynamic> m) => ShItem(
        id: '${m['id']}',
        grp: '${m['grp'] ?? ''}',
        sectionNo: _int(m['section_no']),
        brand: '${m['brand'] ?? ''}',
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        soh: '${m['soh'] ?? ''}',
        qty: '${m['qty'] ?? ''}',
      );
}

class MItem {
  MItem({required this.name, required this.code, required this.unit, required this.sectionNo, required this.brand});
  final String name;
  final String code;
  final String unit;
  final int sectionNo;
  final String brand;

  factory MItem.fromJson(Map<String, dynamic> m) => MItem(
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        unit: '${m['unit'] ?? ''}',
        sectionNo: _int(m['section_no']),
        brand: '${m['brand'] ?? ''}',
      );
}

class Item86 {
  Item86({required this.id, required this.grp, required this.brand, required this.name, required this.code, required this.sectionNo, required this.markedAt});
  final String id;
  final String grp;
  final String brand;
  final String name;
  final String code;
  final int sectionNo;
  final DateTime? markedAt;

  factory Item86.fromJson(Map<String, dynamic> m) => Item86(
        id: '${m['id']}',
        grp: '${m['grp'] ?? ''}',
        brand: '${m['section'] ?? ''}',
        name: '${m['name'] ?? ''}',
        code: '${m['code'] ?? ''}',
        sectionNo: _int(m['section_no']),
        markedAt: DateTime.tryParse('${m['created_at'] ?? ''}'),
      );
}

class _PrintPreviewPage extends StatelessWidget {
  const _PrintPreviewPage({required this.title, required this.builder});
  final String title;
  final Future<Uint8List> Function() builder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(backgroundColor: _kBg, title: Text('Print preview: $title')),
      body: PdfPreview(
        build: (PdfPageFormat _) => builder(),
        canChangeOrientation: false,
        canChangePageFormat: false,
        allowPrinting: true,
        allowSharing: true,
        pdfFileName: '$title.pdf',
      ),
    );
  }
}

class SharedListPage extends StatefulWidget {
  const SharedListPage({super.key, this.initialPage = 'CK'});
  final String initialPage;

  @override
  State<SharedListPage> createState() => _SharedListPageState();
}

class _SharedListPageState extends State<SharedListPage> {
  late String _page;
  int? _selectedSection;
  String? _selectedBrand;
  String _q = '';
  List<ShItem> _items = <ShItem>[];
  List<MItem> _master = <MItem>[];
  List<Item86> _eighty = <Item86>[];
  Map<String, String> _sched = <String, String>{};
  bool _submittedToday = false;
  Timer? _timer;
  Timer? _clockTimer;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage;
    _loadMaster();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _page == '86' && _eighty.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _clockTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  bool get _isGroup => _page == 'CK' || _page == 'WH' || _page == 'RL';
  bool get _hasOrder => _page == 'CK' || _page == 'WH';
  String get _grp => _page;

  Future<void> _refresh() async {
    await Future.wait([_loadItems(), _loadSchedule(), _loadSubmitted(), _load86()]);
  }

  Future<void> _loadMaster() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_master', {'select': 'name,code,unit,section_no,brand', 'order': 'section_no.asc,brand.asc,name.asc', 'limit': '1000'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) setState(() => _master = list.map((e) => MItem.fromJson(Map<String, dynamic>.from(e as Map))).toList());
    } catch (e) {
      _snack('Could not load item list: $e');
    }
  }

  Future<void> _loadItems() async {
    try {
      final http.Response res = await http.get(_rest('wh_items', {'select': '*', 'order': 'section_no.asc,brand.asc,name.asc'}), headers: _h);
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) setState(() => _items = list.map((e) => ShItem.fromJson(Map<String, dynamic>.from(e as Map))).toList());
    } catch (e) {
      _snack('Could not load orders: $e');
    }
  }

  Future<void> _loadSchedule() async {
    try {
      final http.Response res = await http.get(_rest('wh_schedule', {'select': '*'}), headers: _h);
      if (res.statusCode != 200) return;
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      final Map<String, String> m = <String, String>{};
      for (final dynamic e in list) {
        m['${e['grp']}|${e['section']}'] = '${e['days'] ?? ''}';
      }
      if (mounted) setState(() => _sched = m);
    } catch (_) {}
  }

  Future<void> _loadSubmitted() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_submissions', {'select': 'id', 'grp': 'eq.$_grp', 'submitted_on': 'eq.${_todayIso()}', 'limit': '1'}),
        headers: _h,
      );
      if (res.statusCode != 200) return;
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) setState(() => _submittedToday = list.isNotEmpty);
    } catch (_) {}
  }

  Future<void> _load86() async {
    try {
      final http.Response res = await http.get(
        _rest('wh_86', {'select': '*', 'marked_on': 'eq.${_todayIso()}', 'order': 'name.asc'}),
        headers: _h,
      );
      if (res.statusCode != 200) return;
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) setState(() => _eighty = list.map((e) => Item86.fromJson(Map<String, dynamic>.from(e as Map))).toList());
    } catch (_) {}
  }

  bool _is86(String name, String brand) => _eighty.any((Item86 x) => x.name == name && x.brand == brand);

  // Marks any master item as 86 for today (used from the 86 page search and long-press).
  Future<void> _mark86Master(MItem m) async {
    if (_is86(m.name, m.brand)) {
      _snack('Already 86 today');
      return;
    }
    try {
      final http.Response res = await http.post(
        _rest('wh_86'),
        headers: _h,
        body: jsonEncode({'grp': 'ALL', 'section': m.brand, 'section_no': m.sectionNo, 'name': m.name, 'code': m.code, 'marked_on': _todayIso()}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Marked 86: ${m.name}');
      await _load86();
    } catch (e) {
      _snack('Could not mark 86: $e');
    }
  }

  // Search box to pick any item to mark as 86.
  Future<void> _add86FromSearch() async {
    final MItem? picked = await showModalBottomSheet<MItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _kSurface,
      builder: (BuildContext ctx) => _ItemPickSheet(items: _master),
    );
    if (picked != null) await _mark86Master(picked);
  }

  // Opens an 86 item again: it is removed from today's 86 list.
  Future<void> _open86(Item86 x) async {
    setState(() => _eighty.removeWhere((Item86 e) => e.id == x.id));
    try {
      final http.Response res = await http.delete(_rest('wh_86', {'id': 'eq.${x.id}'}), headers: _h);
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Opened: ${x.name}');
    } catch (e) {
      _snack('Could not open: $e');
      await _load86();
    }
  }

  String _daysOf(int sectionNo) => _sched['$_grp|$sectionNo'] ?? '';

  List<MItem> get _itemsForPage => _master;

  List<ShItem> get _rows => _items.where((ShItem i) => i.grp == _grp).toList();

  Future<void> _save(MItem m, String soh, String qty, String unit) async {
    final List<ShItem> same = _rows.where(
      (ShItem i) => i.sectionNo == m.sectionNo && i.brand == m.brand && i.name == m.name,
    ).toList();
    try {
      late final http.Response res;
      if (same.isNotEmpty) {
        final Map<String, dynamic> changes = {'soh': soh};
        if (_page != 'RL') {
          changes['qty'] = qty;
          changes['unit'] = unit;
        }
        res = await http.patch(
          _rest('wh_items', {'id': 'eq.${same.first.id}'}),
          headers: _h,
          body: jsonEncode(changes),
        );
      } else {
        final Map<String, dynamic> payload = {
          'grp': _grp,
          'section': m.brand,
          'section_no': m.sectionNo,
          'brand': m.brand,
          'name': m.name,
          'code': m.code,
          'soh': soh,
        };
        if (_page == 'RL') {
          payload['unit'] = m.unit;
        } else {
          payload['unit'] = unit;
          payload['qty'] = qty;
        }
        res = await http.post(
          _rest('wh_items'),
          headers: _h,
          body: jsonEncode(payload),
        );
      }
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Saved');
      await _loadItems();
    } catch (e) {
      _snack('Could not save: $e');
    }
  }

  Future<void> _patch(ShItem it, {String? soh, String? qty, String? unit}) async {
    final Map<String, dynamic> body = {};
    if (soh != null) body['soh'] = soh;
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

  Future<void> _pickMaster(MItem m) async {
    final TextEditingController sohCtrl = TextEditingController();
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
                controller: sohCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Stock on hand'),
              ),
              if (_hasOrder)
                TextField(
                  controller: qtyCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Order quantity'),
                ),
              if (_page != 'RL') ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: unit,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [for (final String u in _units) DropdownMenuItem<String>(value: u, child: Text(u))],
                  onChanged: (String? v) => setD(() => unit = v ?? unit),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final String soh = sohCtrl.text.trim();
    final String qty = _hasOrder ? qtyCtrl.text.trim() : '';
    if (soh.isEmpty && qty.isEmpty) return;
    await _save(m, soh, qty, _page == 'RL' ? m.unit : unit);
  }

  Future<void> _setDays(int sectionNo) async {
    final Set<String> chosen = _daysOf(sectionNo).split(',').where((String d) => d.isNotEmpty).toSet();
    final Set<String>? result = await showDialog<Set<String>>(
      context: context,
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx2, StateSetter setD) => AlertDialog(
          title: Text('Order days: ${_sectionLabel[sectionNo]}'),
          content: Wrap(
            spacing: 8,
            children: [
              for (final String d in _weekdays)
                FilterChip(
                  label: Text(d),
                  selected: chosen.contains(d),
                  onSelected: (bool v) => setD(() => v ? chosen.add(d) : chosen.remove(d)),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, chosen), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (result == null) return;
    final String days = _weekdays.where(result.contains).join(',');
    try {
      final http.Response res = await http.post(
        _rest('wh_schedule'),
        headers: {..._h, 'Prefer': 'resolution=merge-duplicates,return=representation'},
        body: jsonEncode({'grp': _grp, 'section': '$sectionNo', 'days': days}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      await _loadSchedule();
    } catch (e) {
      _snack('Could not save days: $e');
    }
  }

  Future<void> _submitToday() async {
    final List<ShItem> rows = _rows;
    if (rows.isEmpty) {
      _snack('Nothing to submit');
      return;
    }
    final List<Map<String, dynamic>> payload = [
      for (final ShItem r in rows)
        {'section': _sectionLabel[r.sectionNo], 'brand': r.brand, 'code': r.code, 'item': r.name, 'stock_on_hand': r.soh, 'order': r.qty, 'unit': r.unit},
    ];
    try {
      final http.Response res = await http.post(
        _rest('wh_submissions'),
        headers: _h,
        body: jsonEncode({'grp': _grp, 'submitted_on': _todayIso(), 'payload': payload}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Submitted for today');
      setState(() => _submittedToday = true);
    } catch (e) {
      _snack('Could not submit: $e');
    }
  }

  List<ShItem> _printRows() => _rows.where((ShItem i) => _hasOrder ? (i.soh.isNotEmpty || i.qty.isNotEmpty) : i.soh.isNotEmpty).toList();

  Future<Uint8List> _buildPdf() async {
    final List<ShItem> rows = _printRows();
    final DateTime n = DateTime.now();
    final List<String> headers = _hasOrder
        ? ['Code', 'Item', 'Stock on hand', 'Order', 'Unit']
        : ['Code', 'Item', 'Stock on hand', 'Unit'];
    final List<List<String>> data = <List<String>>[];
    int? lastSec;
    String? lastBrand;
    for (final ShItem r in rows) {
      if (r.sectionNo != lastSec) {
        data.add([_sectionLabel[r.sectionNo] ?? '', '', '', if (_hasOrder) '', if (_hasOrder) '' else '']);
        lastSec = r.sectionNo;
        lastBrand = null;
      }
      if (r.brand != lastBrand) {
        data.add(['  ${r.brand}', '', '', if (_hasOrder) '', if (_hasOrder) '' else '']);
        lastBrand = r.brand;
      }
      data.add(_hasOrder ? [r.code, r.name, r.soh, r.qty, r.unit] : [r.code, r.name, r.soh, r.unit]);
    }
    final pw.Document doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context ctx) => [
          pw.Text(_titles[_page] ?? '', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('Date: ${n.day}/${n.month}/${n.year} (${_todayWeekday()})'),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(headers: headers, data: data),
        ],
      ),
    );
    return doc.save();
  }

  void _openPrintPreview() {
    if (_printRows().isEmpty) {
      _snack('Nothing to print');
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => _PrintPreviewPage(title: _titles[_page] ?? 'Order', builder: _buildPdf)),
    );
  }

  Future<void> _shareText() async {
    final List<ShItem> rows = _printRows();
    if (rows.isEmpty) {
      _snack('Nothing to share');
      return;
    }
    final StringBuffer buf = StringBuffer('*${_titles[_page]}* (${_todayIso()})\n');
    int? lastSec;
    String? lastBrand;
    for (final ShItem r in rows) {
      if (r.sectionNo != lastSec) {
        buf.writeln('\n*${_sectionLabel[r.sectionNo]}*');
        lastSec = r.sectionNo;
        lastBrand = null;
      }
      if (r.brand != lastBrand) {
        buf.writeln('_${r.brand}_');
        lastBrand = r.brand;
      }
      buf.writeln(_hasOrder
          ? '${r.code} | ${r.name} | SOH: ${r.soh} | Order: ${r.qty} ${r.unit}'
          : '${r.code} | ${r.name} | SOH: ${r.soh} ${r.unit}');
    }
    await Share.share(buf.toString());
  }

  Widget _itemTile(MItem m) {
    final bool is86 = _is86(m.name, m.brand);
    return ListTile(
      dense: true,
      title: Text(m.name, style: TextStyle(color: is86 ? _kAlarm : null)),
      subtitle: Text(
        '${m.code.isEmpty ? '' : '${m.code} \u2022 '}${_displayBrand(m.brand)}${is86 ? '  \u2022  86' : ''}',
        style: TextStyle(color: is86 ? _kAlarm : _kMuted, fontSize: 12),
      ),
      trailing: _page == 'RL'
          ? Text('SOH: ${_savedRowFor(m)?.soh ?? '-'}', style: const TextStyle(color: _kAccent, fontWeight: FontWeight.w700))
          : const Icon(Icons.add_circle_outline, color: _kAccent),
      onTap: () => _pickMaster(m),
      onLongPress: () => _mark86Master(m),
    );
  }

  Widget _browseBack(String title, VoidCallback onTap) => ListTile(
        leading: const Icon(Icons.arrow_back, color: _kAccent),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        trailing: const Icon(Icons.chevron_right, color: _kMuted),
        onTap: onTap,
      );

  Widget _sectionBrandBrowser({
    required List<MItem> all,
    required Widget Function(MItem item) itemBuilder,
    String emptyMessage = 'No items found',
  }) {
    if (_selectedSection == null) {
      return ListView(
        children: [
          for (final int section in _sectionOrder)
            Builder(builder: (BuildContext context) {
              final List<MItem> sectionItems = all.where((MItem m) => m.sectionNo == section).toList();
              final int brandCount = sectionItems.map((MItem m) => m.brand).toSet().length;
              return Card(
                color: _kSurface,
                margin: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: ListTile(
                  leading: const Icon(Icons.grid_view_rounded, color: _kAccent),
                  title: Text(_sectionLabel[section] ?? 'Section $section', style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    '$brandCount brands  •  ${sectionItems.length} items${_hasOrder && _daysOf(section).isNotEmpty ? '  •  ${_daysOf(section)}' : ''}',
                    style: const TextStyle(color: _kMuted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_hasOrder)
                        IconButton(
                          tooltip: 'Order days',
                          icon: const Icon(Icons.event_repeat, size: 20),
                          onPressed: () => _setDays(section),
                        ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => setState(() { _selectedSection = section; _selectedBrand = null; }),
                ),
              );
            }),
        ],
      );
    }

    final int section = _selectedSection!;
    final List<MItem> sectionItems = all.where((MItem m) => m.sectionNo == section).toList();
    if (_selectedBrand == null) {
      final List<String> brands = sectionItems.map((MItem m) => m.brand).where((String b) => b.trim().isNotEmpty).toSet().toList();
      return ListView(
        children: [
          _browseBack(_sectionLabel[section] ?? 'Section $section', () => setState(() { _selectedSection = null; _selectedBrand = null; })),
          if (brands.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(emptyMessage, style: const TextStyle(color: _kMuted)))),
          for (final String brand in brands)
            Card(
              color: _kSurface,
              margin: const EdgeInsets.fromLTRB(12, 5, 12, 5),
              child: ListTile(
                leading: const Icon(Icons.storefront_outlined, color: _kAccent),
                title: Text(_displayBrand(brand), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${sectionItems.where((MItem m) => m.brand == brand).length} items', style: const TextStyle(color: _kMuted)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _selectedBrand = brand),
              ),
            ),
        ],
      );
    }

    final List<MItem> brandItems = sectionItems.where((MItem m) => m.brand == _selectedBrand).toList();
    return ListView(
      children: [
        _browseBack('${_sectionLabel[section] ?? 'Section $section'} / ${_displayBrand(_selectedBrand!)}', () => setState(() => _selectedBrand = null)),
        if (brandItems.isEmpty)
          Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(emptyMessage, style: const TextStyle(color: _kMuted)))),
        for (final MItem item in brandItems) itemBuilder(item),
      ],
    );
  }

  ShItem? _savedRowFor(MItem m) {
    for (final ShItem row in _rows) {
      if (row.sectionNo == m.sectionNo && row.brand == m.brand && row.name == m.name) return row;
    }
    return null;
  }

  Widget _runningLowTile(MItem m) {
    final ShItem? saved = _savedRowFor(m);
    return Card(
      color: _kSurface,
      margin: const EdgeInsets.fromLTRB(12, 3, 12, 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                if (m.code.isNotEmpty) Text(m.code, style: const TextStyle(color: _kMuted, fontSize: 12)),
              ]),
            ),
            SizedBox(
              width: 128,
              child: TextFormField(
                key: ValueKey<String>('rl-${m.sectionNo}-${m.brand}-${m.name}-${saved?.soh ?? ''}'),
                initialValue: saved?.soh ?? '',
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Stock on Hand', isDense: true, border: OutlineInputBorder()),
                onFieldSubmitted: (String value) => _save(m, value.trim(), '', m.unit),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _itemsTab() {
    final String q = _q.toLowerCase();
    final List<MItem> all = _itemsForPage.where((MItem m) => q.isEmpty || m.name.toLowerCase().contains(q) || m.brand.toLowerCase().contains(q)).toList();
    return _sectionBrandBrowser(
      all: all,
      emptyMessage: 'No items found in this section',
      itemBuilder: (MItem m) => _page == 'RL' ? _runningLowTile(m) : _itemTile(m),
    );
  }


  Widget _orderRow(ShItem it) {
    final bool is86 = _is86(it.name, it.brand);
    return Container(
      key: ValueKey<String>(it.id),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: is86 ? const Color(0xFF2A0B0B) : _kSurface,
        border: Border.all(color: is86 ? _kAlarm : _kBorder, width: is86 ? 2 : 1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (it.code.isNotEmpty) Text('${it.code}  ', style: const TextStyle(color: _kMuted, fontSize: 12)),
              Expanded(
                child: Text(it.name, style: TextStyle(fontWeight: FontWeight.w600, color: is86 ? _kAlarm : null)),
              ),
              if (is86) const Text('86', style: TextStyle(color: _kAlarm, fontWeight: FontWeight.w900)),
              IconButton(
                tooltip: 'Mark 86 today',
                icon: const Icon(Icons.block, color: _kAlarm),
                onPressed: is86 ? null : () => _mark86Master(MItem(name: it.name, code: it.code, unit: it.unit, sectionNo: it.sectionNo, brand: it.brand)),
              ),
              IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline, color: _kMuted), onPressed: () => _delete(it)),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: it.soh,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Stock on hand', isDense: true, border: OutlineInputBorder()),
                  onFieldSubmitted: (String v) {
                    it.soh = v;
                    _patch(it, soh: v);
                  },
                ),
              ),
              if (_hasOrder) ...[
                const SizedBox(width: 6),
                Expanded(
                  child: TextFormField(
                    initialValue: it.qty,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Order', isDense: true, border: OutlineInputBorder()),
                    onFieldSubmitted: (String v) {
                      it.qty = v;
                      _patch(it, qty: v);
                    },
                  ),
                ),
              ],
              const SizedBox(width: 6),
              SizedBox(
                width: 104,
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
            ],
          ),
        ],
      ),
    );
  }

  Widget _orderTab() {
    final List<ShItem> rows = _rows;
    final List<MItem> orderItems = rows
        .map((ShItem r) => MItem(name: r.name, code: r.code, unit: r.unit, sectionNo: r.sectionNo, brand: r.brand))
        .toList();
    return Column(
      children: [
        Expanded(
          child: _sectionBrandBrowser(
            all: orderItems,
            emptyMessage: 'এই ব্র্যান্ডে এখনো কোনো অর্ডার নেই',
            itemBuilder: (MItem m) {
              final ShItem row = rows.firstWhere((ShItem r) => r.sectionNo == m.sectionNo && r.brand == m.brand && r.name == m.name);
              return _orderRow(row);
            },
          ),
        ),
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(_submittedToday ? 'Submitted today' : 'Not submitted today',
                      style: TextStyle(color: _submittedToday ? _kAccent : _kBad)),
                ),
                FilledButton.icon(onPressed: _submitToday, icon: const Icon(Icons.task_alt), label: const Text('Submit today')),
              ],
            ),
          ),
      ],
    );
  }

  Widget _groupBody() {
    Widget itemsWithSearch() => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (String v) => setState(() => _q = v.trim()),
                decoration: const InputDecoration(
                  hintText: 'Search item or brand',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            Expanded(child: _itemsTab()),
          ],
        );
    if (!_hasOrder) return itemsWithSearch();
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(tabs: [Tab(text: 'Items'), Tab(text: 'Order')]),
          Expanded(child: TabBarView(children: [itemsWithSearch(), _orderTab()])),
        ],
      ),
    );
  }

  Widget _eightySixRow(Item86 x) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 3, 12, 7),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF2A0B0B),
        border: Border.all(color: _kAlarm, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.block, color: _kAlarm),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(x.name, style: const TextStyle(color: _kAlarm, fontWeight: FontWeight.w800)),
                Text('${x.code.isEmpty ? '' : '${x.code} • '}${_displayBrand(x.brand)}', style: const TextStyle(color: _kMuted, fontSize: 12)),
                const SizedBox(height: 5),
                Text(x.markedAt == null ? '86 time: unavailable' : '86 since: ${_format86Timestamp(x.markedAt!)}',
                    style: const TextStyle(color: _kMuted, fontSize: 11)),
                Text(x.markedAt == null ? 'Elapsed: unavailable' : 'Elapsed: ${_format86Elapsed(DateTime.now().difference(x.markedAt!.toLocal()))}',
                    style: const TextStyle(color: _kAccent, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _kAccent, foregroundColor: _kBg),
            onPressed: () => _open86(x),
            child: const Text('Open'),
          ),
        ],
      ),
    );
  }

  Widget _eightySixBody() {
    final List<MItem> markedItems = _eighty
        .map((Item86 x) => MItem(name: x.name, code: x.code, unit: 'Piece', sectionNo: x.sectionNo, brand: x.brand))
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Date: ${_todayIso()} (${_todayWeekday()})  •  ${_eighty.length} items', style: const TextStyle(color: _kMuted)),
          ),
        ),
        Expanded(
          child: _sectionBrandBrowser(
            all: markedItems,
            emptyMessage: 'এই সেকশনে এখন কোনো 86 আইটেম নেই',
            itemBuilder: (MItem m) {
              final Item86 x = _eighty.firstWhere((Item86 item) => item.sectionNo == m.sectionNo && item.brand == m.brand && item.name == m.name);
              return _eightySixRow(x);
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_isGroup) {
      body = _groupBody();
    } else if (_page == '86') {
      body = _eightySixBody();
    } else {
      body = const Center(child: Text('Coming soon', style: TextStyle(color: _kMuted)));
    }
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
          if (_page == 'CK' || _page == 'WH') IconButton(tooltip: 'Print preview', icon: const Icon(Icons.print_outlined), onPressed: _openPrintPreview),
          if (_page == 'CK' || _page == 'WH') IconButton(tooltip: 'Share', icon: const Icon(Icons.share_outlined), onPressed: _shareText),
        ],
      ),
      floatingActionButton: _page == '86'
          ? FloatingActionButton.extended(
              backgroundColor: _kAlarm,
              foregroundColor: Colors.white,
              onPressed: _add86FromSearch,
              icon: const Icon(Icons.block),
              label: const Text('Add 86'),
            )
          : null,
      drawer: Drawer(
        backgroundColor: _kSurface,
        child: SafeArea(
          child: ListView(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Text('Menu', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              for (final String k in ['CK', 'WH', 'RL', '86'])
                ListTile(
                  selected: _page == k,
                  selectedColor: k == '86' ? _kAlarm : _kAccent,
                  leading: k == '86' ? const Icon(Icons.block, color: _kAlarm) : null,
                  title: Text(
                    _titles[k] ?? k,
                    style: k == '86' ? const TextStyle(color: _kAlarm, fontWeight: FontWeight.w800) : null,
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    setState(() {
                      _page = k;
                      _selectedSection = null;
                      _selectedBrand = null;
                      _q = '';
                      _searchCtrl.clear();
                      _submittedToday = false;
                    });
                    _refresh();
                  },
                ),
            ],
          ),
        ),
      ),
      body: body,
    );
  }
}

// Searchable list of master items, returns the chosen one.
class _ItemPickSheet extends StatefulWidget {
  const _ItemPickSheet({required this.items});
  final List<MItem> items;

  @override
  State<_ItemPickSheet> createState() => _ItemPickSheetState();
}

class _ItemPickSheetState extends State<_ItemPickSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final String q = _q.toLowerCase();
    final List<MItem> hits = widget.items.where((MItem m) => q.isEmpty || m.name.toLowerCase().contains(q)).take(200).toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(left: 12, right: 12, top: 12, bottom: MediaQuery.of(context).viewInsets.bottom + 12),
        child: SizedBox(
          height: 480,
          child: Column(
            children: [
              TextField(
                autofocus: true,
                onChanged: (String v) => setState(() => _q = v.trim()),
                decoration: const InputDecoration(
                  hintText: 'Search item to mark 86',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: hits.length,
                  itemBuilder: (BuildContext c, int i) {
                    final MItem m = hits[i];
                    return ListTile(
                      dense: true,
                      title: Text(m.name),
                      subtitle: Text(
                        '${m.code.isEmpty ? '' : '${m.code} \u2022 '}${m.brand}',
                        style: const TextStyle(color: _kMuted, fontSize: 12),
                      ),
                      trailing: const Icon(Icons.block, color: _kAlarm),
                      onTap: () => Navigator.pop(context, m),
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

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

const Color _kBg = Color(0xFF07080D);
const Color _kSurface = Color(0xFF13151E);
const Color _kBorder = Color(0xFF222636);
const Color _kMuted = Color(0xFF8A8FA3);
const Color _kAccent = Color(0xFF36E3C4);
const Color _kAlarm = Color(0xFFFF3B3B);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

// Bahrain numbers: country code 973 followed by 8 digits.
const String _bhCode = '973';

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

class NotifyNumber {
  NotifyNumber({required this.id, required this.label, required this.phone, required this.active});
  final String id;
  final String label;
  final String phone;
  bool active;

  factory NotifyNumber.fromJson(Map<String, dynamic> m) => NotifyNumber(
        id: '${m['id']}',
        label: '${m['label'] ?? ''}',
        phone: '${m['phone'] ?? ''}',
        active: m['active'] != false,
      );
}

class NotifyNumbersPage extends StatefulWidget {
  const NotifyNumbersPage({super.key});

  @override
  State<NotifyNumbersPage> createState() => _NotifyNumbersPageState();
}

class _NotifyNumbersPageState extends State<NotifyNumbersPage> {
  List<NotifyNumber> _list = <NotifyNumber>[];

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
    try {
      final http.Response res = await http.get(
        _rest('wh_notify_numbers', {'select': '*', 'order': 'created_at.asc'}),
        headers: _h,
      );
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final List<dynamic> list = jsonDecode(res.body) as List<dynamic>;
      if (mounted) {
        setState(() => _list = list.map((dynamic e) => NotifyNumber.fromJson(Map<String, dynamic>.from(e as Map))).toList());
      }
    } catch (e) {
      _snack('Could not load numbers: $e');
    }
  }

  // Accepts 8 local digits or the full 973XXXXXXXX form, and returns 973XXXXXXXX.
  String? _normalizeBahrain(String input) {
    String d = input.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.startsWith('00')) d = d.substring(2);
    if (d.length == 8) d = '$_bhCode$d';
    if (!d.startsWith(_bhCode) || d.length != 11) return null;
    return d;
  }

  Future<void> _add() async {
    final TextEditingController labelCtrl = TextEditingController();
    final TextEditingController phoneCtrl = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Add Bahrain WhatsApp number'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: labelCtrl,
              decoration: const InputDecoration(labelText: 'Name (e.g. Manager)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Bahrain number',
                hintText: '973XXXXXXXX or 8 digits',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true) return;
    final String? phone = _normalizeBahrain(phoneCtrl.text);
    if (phone == null) {
      _snack('Enter a Bahrain number: 8 digits, or 973 followed by 8 digits');
      return;
    }
    try {
      final http.Response res = await http.post(
        _rest('wh_notify_numbers'),
        headers: _h,
        body: jsonEncode({'label': labelCtrl.text.trim(), 'phone': phone, 'active': true}),
      );
      if (res.statusCode >= 300) throw Exception('this number may already be added');
      _snack('Number added');
      await _load();
    } catch (e) {
      _snack('Could not add: $e');
    }
  }

  Future<void> _toggle(NotifyNumber n, bool v) async {
    setState(() => n.active = v);
    try {
      final http.Response res = await http.patch(
        _rest('wh_notify_numbers', {'id': 'eq.${n.id}'}),
        headers: _h,
        body: jsonEncode({'active': v}),
      );
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
    } catch (e) {
      _snack('Could not update: $e');
      await _load();
    }
  }

  Future<void> _delete(NotifyNumber n) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete this number?'),
        content: Text('${n.label.isEmpty ? '' : '${n.label}  '}+${n.phone}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final http.Response res = await http.delete(_rest('wh_notify_numbers', {'id': 'eq.${n.id}'}), headers: _h);
      if (res.statusCode >= 300) throw Exception('HTTP ${res.statusCode}');
      _snack('Deleted');
      await _load();
    } catch (e) {
      _snack('Could not delete: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(backgroundColor: _kBg, title: const Text('86 alert numbers (Bahrain)')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: _kAccent,
        foregroundColor: _kBg,
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: const Text('Add number'),
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _kSurface, border: Border.all(color: _kBorder), borderRadius: BorderRadius.circular(12)),
            child: const Text(
              'When an item is marked 86, a WhatsApp message goes to every number that is switched on here. '
              'Numbers are Bahrain numbers (973 + 8 digits). Switch a number off to pause it, or delete it. '
              'WhatsApp sending is activated after the WhatsApp connection is set up.',
              style: TextStyle(color: _kMuted, fontSize: 13, height: 1.4),
            ),
          ),
          Expanded(
            child: _list.isEmpty
                ? const Center(child: Text('No numbers yet. Tap Add number.', style: TextStyle(color: _kMuted)))
                : ListView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                    children: [
                      for (final NotifyNumber n in _list)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: _kSurface,
                            border: Border.all(color: n.active ? _kAccent : _kBorder),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(n.label.isEmpty ? 'No name' : n.label,
                                        style: const TextStyle(fontWeight: FontWeight.w700)),
                                    Text('+${n.phone}', style: const TextStyle(color: _kMuted, fontSize: 13)),
                                  ],
                                ),
                              ),
                              Switch(value: n.active, onChanged: (bool v) => _toggle(n, v)),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(Icons.delete_outline, color: _kAlarm),
                                onPressed: () => _delete(n),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

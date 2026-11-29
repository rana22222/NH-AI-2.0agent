import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

const Color _kBg = Color(0xFF07080D);

const String _sbHost = 'gvoicmokqsewhuvrkigx.supabase.co';
const String _sbKey = 'sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih';

const List<String> _wd = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
const List<String> _mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

Map<String, String> get _h => {
      'apikey': _sbKey,
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };

Uri _rest(String table, [Map<String, String>? query]) => Uri.https(_sbHost, '/rest/v1/$table', query);

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _short(String iso) {
  final DateTime d = DateTime.parse(iso);
  return '${d.day.toString().padLeft(2, '0')}-${_mo[d.month - 1]}';
}

// Colours taken from the schedule photo.
PdfColor? _shiftBg(String s) {
  final String u = s.trim().toUpperCase();
  if (u == 'OFF') return PdfColor.fromHex('FFD966');
  if (u == 'V') return PdfColor.fromHex('22DD22');
  if (u == 'PH') return PdfColor.fromHex('9DC3E6');
  return null;
}

pw.Widget _cell(String text, {PdfColor? bg, bool bold = false, PdfColor fg = PdfColors.black}) {
  return pw.Container(
    color: bg,
    alignment: pw.Alignment.center,
    padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 4),
    constraints: const pw.BoxConstraints(minHeight: 20),
    child: pw.Text(
      text,
      textAlign: pw.TextAlign.center,
      style: pw.TextStyle(fontSize: 8, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: fg),
    ),
  );
}

class RosterPrintPage extends StatelessWidget {
  const RosterPrintPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(backgroundColor: _kBg, title: const Text('Roster print preview')),
      body: PdfPreview(
        build: (PdfPageFormat _) => _buildPdf(),
        canChangeOrientation: false,
        canChangePageFormat: false,
        allowPrinting: true,
        allowSharing: true,
        pdfFileName: 'roster.pdf',
      ),
    );
  }
}

Future<Uint8List> _emptyPdf(String msg) async {
  final pw.Document doc = pw.Document();
  doc.addPage(pw.Page(build: (pw.Context ctx) => pw.Center(child: pw.Text(msg))));
  return doc.save();
}

Future<Uint8List> _buildPdf() async {
  final http.Response last = await http.get(
    _rest('wh_roster', {'select': 'shift_date', 'order': 'shift_date.desc', 'limit': '1'}),
    headers: _h,
  );
  final List<dynamic> lastList = jsonDecode(last.body) as List<dynamic>;
  if (lastList.isEmpty) return _emptyPdf('No roster saved yet');

  final DateTime latest = DateTime.parse('${(lastList.first as Map)['shift_date']}');
  final DateTime start = latest.subtract(const Duration(days: 6));
  final List<String> dates = [for (int i = 0; i < 7; i++) _iso(start.add(Duration(days: i)))];

  final http.Response rr = await http.get(
    _rest('wh_roster', {'select': '*', 'shift_date': 'gte.${dates.first}', 'order': 'section.asc,name.asc'}),
    headers: _h,
  );
  final List<dynamic> rows = jsonDecode(rr.body) as List<dynamic>;

  final http.Response br = await http.get(_rest('wh_ph_balance', {'select': '*'}), headers: _h);
  final Map<String, int> balances = <String, int>{};
  if (br.statusCode == 200) {
    for (final dynamic e in jsonDecode(br.body) as List<dynamic>) {
      balances['${e['name']}'.trim().toLowerCase()] = e['balance'] is num ? (e['balance'] as num).toInt() : 0;
    }
  }

  // One entry per person, in section order, with 7 shift slots.
  final List<String> order = <String>[];
  final Map<String, Map<String, dynamic>> people = <String, Map<String, dynamic>>{};
  for (final dynamic r in rows) {
    final String name = '${r['name']}';
    final String key = name.toLowerCase();
    if (!people.containsKey(key)) {
      people[key] = {'section': '${r['section']}', 'name': name, 'shifts': List<String>.filled(7, '')};
      order.add(key);
    }
    final int idx = dates.indexOf('${r['shift_date']}');
    if (idx >= 0) (people[key]!['shifts'] as List<String>)[idx] = '${r['shift']}';
  }

  final List<pw.TableRow> table = <pw.TableRow>[];
  // Header row: NAME, weekday + date for each day, PH.
  table.add(pw.TableRow(children: [
    _cell('NAME', bold: true),
    for (int i = 0; i < 7; i++)
      _cell('${_wd[i]}\n${_short(dates[i])}', bg: PdfColor.fromHex('9DC3E6'), bold: true),
    _cell('PH', bg: PdfColor.fromHex('9DC3E6'), bold: true),
  ]));

  String? lastSection;
  for (final String key in order) {
    final Map<String, dynamic> p = people[key]!;
    final String section = p['section'] as String;
    if (section != lastSection) {
      table.add(pw.TableRow(children: [
        _cell(section, bg: PdfColors.grey400, bold: true),
        for (int i = 0; i < 8; i++) _cell('', bg: PdfColors.grey400),
      ]));
      lastSection = section;
    }
    final List<String> shifts = p['shifts'] as List<String>;
    final int bal = balances[key] ?? 0;
    table.add(pw.TableRow(children: [
      _cell(p['name'] as String, bg: PdfColor.fromHex('FFFF00'), bold: true),
      for (final String s in shifts) _cell(s, bg: _shiftBg(s)),
      _cell('$bal', bold: true, fg: PdfColor.fromHex('CC0000')),
    ]));
  }

  final pw.Document doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: const pw.EdgeInsets.all(20),
      build: (pw.Context ctx) => [
        pw.Text(
          'Weekly roster  ${_short(dates.first)} - ${_short(dates.last)}  ${start.year}',
          style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'OFF = amber   V = vacation (green)   PH = pending off (blue)   Right column = PH balance',
          style: const pw.TextStyle(fontSize: 8),
        ),
        pw.SizedBox(height: 8),
        pw.Table(
          border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.4),
          columnWidths: {
            0: const pw.FixedColumnWidth(130),
            for (int i = 1; i <= 7; i++) i: const pw.FixedColumnWidth(88),
            8: const pw.FixedColumnWidth(40),
          },
          children: table,
        ),
      ],
    ),
  );
  return doc.save();
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

const _bg=Color(0xFF070B18),_surface=Color(0xFF111A2B),_border=Color(0xFF263650),_muted=Color(0xFF9AAAC2),_accent=Color(0xFF42E8D4),_warn=Color(0xFFFFB547);
const _host='gvoicmokqsewhuvrkigx.supabase.co',_key='sb_publishable_URSism9kAh5hde-DAikIfw_FvwNlUih',_model='gemini-3.5-flash-lite';
const _aiKey=String.fromEnvironment('GEMINI_API_KEY');
const _days=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
Uri _uri([Map<String,String>? q])=>Uri.https(_host,'/rest/v1/wh_roster',q);
Map<String,String> get _headers=>{'apikey':_key,'Content-Type':'application/json','Prefer':'return=representation'};
String _date(DateTime d)=>d.year.toString().padLeft(4,'0')+'-'+d.month.toString().padLeft(2,'0')+'-'+d.day.toString().padLeft(2,'0');
DateTime _monday(DateTime d){final x=DateTime(d.year,d.month,d.day);return x.subtract(Duration(days:x.weekday-1));}
String _week(DateTime s){final e=s.add(const Duration(days:6));return _date(s)+' — '+_date(e);}

class _Person {
  _Person(this.name,this.section,[List<String>? shifts]):shifts=shifts??List<String>.filled(7,'');
  String name,section;final List<String> shifts;
  Map<String,dynamic> json()=>{'name':name,'section':section,'shifts':shifts};
}
class WeeklyRosterPage extends StatefulWidget {
  const WeeklyRosterPage({super.key});
  @override State<WeeklyRosterPage> createState()=>_WeeklyRosterPageState();
}
class _WeeklyRosterPageState extends State<WeeklyRosterPage>{
  DateTime _start=_monday(DateTime.now());
  final List<_Person> _people=[];final List<String> _issues=[];
  bool _busy=false,_saving=false,_draft=false;String _status='Loading roster…';
  @override void initState(){super.initState();_load();}
  void _msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  void _changeWeek(int delta){
    setState((){
      _start=_start.add(Duration(days:7*delta));
      _people.clear();
      _issues.clear();
      _draft=false;
      _status='Loading roster…';
    });
    _load();
  }
  Future<void> _load()async{
    setState(()=>_busy=true);
    try{
      final a=_date(_start),b=_date(_start.add(const Duration(days:6)));
      final r=await http.get(_uri({'select':'*','and':'(shift_date.gte.'+a+',shift_date.lte.'+b+')','order':'section.asc,name.asc,shift_date.asc'}),headers:_headers);
      if(r.statusCode!=200)throw Exception('Load failed '+r.statusCode.toString());
      final grouped=<String,_Person>{};
      for(final item in (jsonDecode(r.body) as List)){
        final row=Map<String,dynamic>.from(item as Map);
        final name=(row['name']??'').toString().trim();if(name.isEmpty)continue;
        final p=grouped.putIfAbsent(name.toLowerCase(),()=>_Person(name,(row['section']??'').toString()));
        final d=DateTime.tryParse((row['shift_date']??'').toString());
        if(d!=null){final index=DateTime(d.year,d.month,d.day).difference(_start).inDays;if(index>=0&&index<7)p.shifts[index]=(row['shift']??'').toString();}
      }
      if(!mounted)return;
      setState(()=>{});
      _people..clear()..addAll(grouped.values);
      _status=_people.isEmpty?'No roster saved for this week':_people.length.toString()+' staff loaded';
      _check();
    }catch(e){_msg(e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  void _check(){
    final found=<String>[];
    for(final p in _people){for(int d=0;d<7;d++){if(p.shifts[d].trim().isEmpty)found.add('Missing shift: '+p.name+' / '+_days[d]+' / '+p.section);}}
    final sections=_people.map((p)=>p.section).toSet();
    for(final sec in sections){for(int d=0;d<7;d++){final active=_people.where((p)=>p.section==sec&&p.shifts[d].trim().isNotEmpty&&!p.shifts[d].toUpperCase().contains('OFF')).length;if(active==0)found.add('No active staff: '+sec+' / '+_days[d]);}}
    if(mounted)setState(()=>{_issues..clear()..addAll(found)});
  }
  Future<void> _edit(_Person p,int day)async{
    final c=TextEditingController(text:p.shifts[day]);
    final value=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(backgroundColor:_surface,title:const Text('Edit shift'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:c,decoration:const InputDecoration(labelText:'Shift time / OFF / PH')),
      Wrap(spacing:6,children:[for(final s in ['OFF','PH','9 am - 6 pm','2 pm - 11 pm'])ActionChip(label:Text(s),onPressed:()=>c.text=s)]),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,c.text.trim()),child:const Text('Save'))]));
    c.dispose();if(value==null)return;setState(()=>p.shifts[day]=value);_check();
  }
  Future<void> _add()async{
    final n=TextEditingController(),s=TextEditingController();
    final p=await showDialog<_Person>(context:context,builder:(ctx)=>AlertDialog(backgroundColor:_surface,title:const Text('Add staff'),content:Column(mainAxisSize:MainAxisSize.min,children:[
      TextField(controller:n,decoration:const InputDecoration(labelText:'Employee name')),TextField(controller:s,decoration:const InputDecoration(labelText:'Section / brand')),
    ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancel')),FilledButton(onPressed:(){if(n.text.trim().isNotEmpty&&s.text.trim().isNotEmpty)Navigator.pop(ctx,_Person(n.text.trim(),s.text.trim()));},child:const Text('Add'))]));
    n.dispose();s.dispose();if(p==null)return;setState(()=>_people.add(p));_draft=true;_check();
  }
  Future<Map<String,dynamic>> _ai(String prompt)async{
    if(_aiKey.isEmpty)throw Exception('Gemini key missing: build with --dart-define=GEMINI_API_KEY=…');
    final r=await http.post(Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/'+_model+':generateContent'),headers:{'Content-Type':'application/json','x-goog-api-key':_aiKey},
      body:jsonEncode({'contents':[{'role':'user','parts':[{'text':prompt}]}],'generationConfig':{'responseMimeType':'application/json','temperature':0.2,'maxOutputTokens':8192}})).timeout(const Duration(seconds:150));
    if(r.statusCode!=200)throw Exception('Gemini '+r.statusCode.toString()+': '+r.body);
    final data=jsonDecode(r.body) as Map<String,dynamic>;final candidates=data['candidates'] as List<dynamic>? ?? [];
    if(candidates.isEmpty)throw Exception('Empty AI response');
    final parts=((candidates.first as Map)['content'] as Map)['parts'] as List<dynamic>;
    final raw=parts.map((e)=>(e as Map)['text'].toString()).join().replaceAll(RegExp(r'\x60{3}(?:json)?'),'').replaceAll(RegExp(r'\x60{3}'),'').trim();
    return Map<String,dynamic>.from(jsonDecode(raw) as Map);
  }
  Future<void> _generate()async{
    if(_people.isEmpty){_msg('Load a saved roster first.');return;}
    setState(()=>_busy=true);
    try{
      final target=_start.add(const Duration(days:7));
      final prompt='Create a PROPOSED Monday-Sunday roster starting '+_date(target)+'. Previous week staff and shifts: '+jsonEncode(_people.map((p)=>p.json()).toList())+
      '. Return JSON only: {"rows":[{"name":"same employee","section":"same section","shifts":["Mon","Tue","Wed","Thu","Fri","Sat","Sun"]}],"issues":[{"title":"issue","detail":"reason"}]}. Keep all employees, invent nobody. Use previous week as starting pattern. Preserve OFF and PH where possible. Do not assume availability, leave approval, qualifications, required staffing or company rules. Flag uncertainties. Seven shift values per person.';
      final answer=await _ai(prompt);final rows=answer['rows'] as List<dynamic>? ?? [];
      if(rows.isEmpty)throw Exception('AI returned no roster rows');
      final draft=< _Person>[];
      for(final item in rows.whereType<Map>()){
        final name=(item['name']??'').toString().trim();if(name.isEmpty)continue;
        final values=item['shifts'] as List<dynamic>? ?? [];
        draft.add(_Person(name,(item['section']??'').toString(),List.generate(7,(i)=>i<values.length?(values[i]??'').toString():'')));
      }
      if(!mounted)return;
      setState(()=>{});
      _start=target;_people..clear()..addAll(draft);_draft=true;
      _check();
      final notes=(answer['issues'] as List<dynamic>? ?? []).whereType<Map>().map((e)=>(e['title']??'AI note').toString()+': '+(e['detail']??'').toString());
      setState(()=>_issues.addAll(notes));
      _status='AI draft ready — review before saving';
      _msg('Next week draft created. Review and edit before saving.');
    }catch(e){_msg(e.toString());}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _analyze()async{
    _check();if(_people.isEmpty)return;
    setState(()=>_busy=true);
    try{
      final a=await _ai('Analyze this roster for visible gaps and risks. Do not invent staff availability or company rules. Return JSON only: {"issues":[{"title":"short title","detail":"specific risk"}]}. Roster: '+jsonEncode(_people.map((p)=>p.json()).toList()));
      final notes=(a['issues'] as List<dynamic>? ?? []).whereType<Map>().map((e)=>(e['title']??'AI note').toString()+': '+(e['detail']??'').toString());
      setState(()=>_issues.addAll(notes));_msg('AI analysis complete.');
    }catch(e){_msg(e.toString());}finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _save()async{
    if(_people.isEmpty)return;setState(()=>_saving=true);
    try{
      final rows=<Map<String,dynamic>>[];
      for(final p in _people){for(int d=0;d<7;d++){final shift=p.shifts[d].trim();rows.add({'shift_date':_date(_start.add(Duration(days:d))),'section':p.section,'name':p.name,'shift':shift,'is_off':shift.toUpperCase().contains('OFF')});}}
      final r=await http.post(_uri({'on_conflict':'shift_date,name'}),headers:{..._headers,'Prefer':'resolution=merge-duplicates,return=minimal'},body:jsonEncode(rows));
      if(r.statusCode>=300)throw Exception('Save failed '+r.statusCode.toString()+': '+r.body);
      _draft=false;_status='Saved '+_people.length.toString()+' staff';_msg('Weekly roster saved.');
    }catch(e){_msg(e.toString());}finally{if(mounted)setState(()=>_saving=false);}
  }
  Future<Uint8List> _pdf(PdfPageFormat format)async{
    final doc=pw.Document();final data=_people.map((p)=>[p.section,p.name,...p.shifts.map((s)=>s.isEmpty?'—':s)]).toList();
    doc.addPage(pw.MultiPage(pageFormat:format.landscape,build:(ctx)=>[
      pw.Text('WEEKLY STAFF ROSTER',style:pw.TextStyle(fontSize:18,fontWeight:pw.FontWeight.bold)),pw.Text(_week(_start)),pw.SizedBox(height:12),
      pw.Table.fromTextArray(headers:['Section','Employee',..._days],data:data,headerStyle:pw.TextStyle(fontSize:8,fontWeight:pw.FontWeight.bold),cellStyle:const pw.TextStyle(fontSize:7),headerDecoration:const pw.BoxDecoration(color:PdfColor(.86,.88,.94)),border:pw.TableBorder.all(color:PdfColors.grey500,width:.4),cellPadding:const pw.EdgeInsets.all(4)),
      pw.SizedBox(height:8),pw.Text(_draft?'DRAFT — REVIEW REQUIRED':'Saved roster'),
    ]));return doc.save();
  }
  Future<void> _print()async{if(_people.isEmpty)return;await Printing.layoutPdf(onLayout:_pdf);}
  Future<void> _share()async{
    if(_people.isEmpty)return;
    try{final bytes=await _pdf(PdfPageFormat.a4);final dir=await getTemporaryDirectory();final f=File(dir.path+'/weekly_roster_'+_date(_start)+'.pdf');await f.writeAsBytes(bytes,flush:true);await Share.shareXFiles([XFile(f.path,mimeType:'application/pdf')],text:'Weekly roster '+_week(_start)+(_draft?' • DRAFT':''));}catch(e){_msg(e.toString());}
  }
  Widget _btn(String t,IconData i,VoidCallback? f)=>OutlinedButton.icon(onPressed:f,icon:Icon(i,size:16),label:Text(t));
  Widget _grid(){
    if(_people.isEmpty)return const Padding(padding:EdgeInsets.all(25),child:Text('No roster saved for this week',style:TextStyle(color:_muted)));
    return SingleChildScrollView(scrollDirection:Axis.horizontal,child:DataTable(headingRowColor:MaterialStateProperty.all(const Color(0xFF202A40)),columns:[
      const DataColumn(label:Text('SECTION')),const DataColumn(label:Text('EMPLOYEE')),...List.generate(7,(i)=>DataColumn(label:Text(_days[i]+' '+_start.add(Duration(days:i)).day.toString()))),
    ],rows:_people.map((p)=>DataRow(cells:[
      DataCell(SizedBox(width:90,child:Text(p.section,style:const TextStyle(color:_accent,fontSize:11)))),
      DataCell(SizedBox(width:110,child:Text(p.name,style:const TextStyle(fontSize:12)))),
      for(int i=0;i<7;i++)DataCell(InkWell(onTap:()=>_edit(p,i),child:Container(constraints:const BoxConstraints(minWidth:76),padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:p.shifts[i].toUpperCase().contains('OFF')?const Color(0xFF352A15):_surface,borderRadius:BorderRadius.circular(7),border:Border.all(color:p.shifts[i].isEmpty?_warn:_border)),child:Text(p.shifts[i].isEmpty?'—':p.shifts[i],style:TextStyle(fontSize:10,color:p.shifts[i].toUpperCase().contains('OFF')?_warn:_accent))))),
    ])).toList()));
  }
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:_bg,appBar:AppBar(backgroundColor:_bg,title:const Text('Weekly Roster'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),body:Column(children:[
    Row(children:[IconButton(onPressed:_busy?null:()=>_changeWeek(-1),icon:const Icon(Icons.chevron_left)),Expanded(child:Text(_week(_start),textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.bold))),IconButton(onPressed:_busy?null:()=>_changeWeek(1),icon:const Icon(Icons.chevron_right))]),
    if(_busy||_saving)const LinearProgressIndicator(),Text(_status,style:const TextStyle(color:_muted,fontSize:11)),
    SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
      _btn('Add staff',Icons.person_add_alt_1,_busy?null:_add),_btn('AI next week',Icons.auto_awesome,_busy?null:_generate),_btn('Analyze',Icons.fact_check,_busy?null:_analyze),_btn('Save',Icons.save,(_busy||_saving)?null:_save),
    ])),
    Row(children:[Expanded(child:_btn('Print preview',Icons.print,_busy?null:_print)),Expanded(child:_btn('Share PDF',Icons.share,_busy?null:_share))]),
    if(_draft)const Text('DRAFT — Review and edit before saving.',style:TextStyle(color:_warn)),
    Expanded(child:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _grid(),const Padding(padding:EdgeInsets.all(12),child:Text('ROSTER CHECKS & AI NOTES',style:TextStyle(color:_accent,fontWeight:FontWeight.bold))),
      ..._issues.map((s)=>Card(color:_surface,child:ListTile(dense:true,leading:const Icon(Icons.warning_amber,color:_warn),title:Text(s)))),
    ]))),
  ]));
}

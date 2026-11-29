import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import 'actions.dart';
import 'doc_scanner.dart';
import 'ai_service.dart';
import 'notify.dart';
import 'vision_service.dart';
import 'shared_list.dart';
import 'roster.dart';
import 'notify_numbers.dart';
import 'roster_print.dart';
import 'ai_command.dart';

void main() {
  runApp(const NhAiAgentApp());
}

const Color kBg = Color(0xFF070B18);
const Color kSurface = Color(0xFF111A2B);
const Color kBorder = Color(0xFF263650);
const Color kMuted = Color(0xFF9AAAC2);
const Color kAccentA = Color(0xFF8B7CFF);
const Color kAccentB = Color(0xFF42E8D4);
const Color kWarn = Color(0xFFFFB547);

class NhAiAgentApp extends StatelessWidget {
  const NhAiAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NHAI Agent',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.dark(primary: kAccentA, secondary: kAccentB, surface: kSurface),
        useMaterial3: true,
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: const Color(0xFF0B1221),
          indicatorColor: Color(0x338B7CFF),
          labelTextStyle: const MaterialStatePropertyAll(TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: kSurface,
          hintStyle: const TextStyle(color: kMuted),
          contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: kBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: kBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: kAccentA, width: 1.4)),
        ),
        snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: kSurface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
      home: const AgentHome(),
    );
  }
}

class Plan {
  Plan(this.id, this.text, this.category);
  final int id;
  final String text;
  final String category;
  String state = 'pending';
  String log = '';
}

class AgentHome extends StatefulWidget {
  const AgentHome({super.key});

  @override
  State<AgentHome> createState() => _AgentHomeState();
}

class _AgentHomeState extends State<AgentHome> {
  final List<Plan> _plans = [];
  final TextEditingController _controller = TextEditingController();
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  int _tab = 0;
  int _nextId = 1;
  bool _listening = false;
  bool _speakReplies = true;
  String? _sttLocale;
  File? _attachment;

  @override
  void initState() {
    super.initState();
    _initVoice();
    NotifyService.init();
  }

  @override
  void dispose() {
    _controller.dispose();
    _speech.stop();
    _tts.stop();
    super.dispose();
  }

  Future<void> _initVoice() async {
    try {
      await _speech.initialize();
      final List<stt.LocaleName> locales = await _speech.locales();
      for (final stt.LocaleName l in locales) {
        if (l.localeId.toLowerCase().startsWith('bn')) {
          _sttLocale = l.localeId;
          break;
        }
      }
    } catch (_) {}
    try {
      await _tts.setLanguage('bn-BD');
      await _tts.setSpeechRate(0.5);
    } catch (_) {}
  }

  // Stops any reply that is still being spoken.
  Future<void> _stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }

  // Removes markdown symbols so the voice does not read them out.
  String _cleanForSpeech(String s) {
    return s
        .replaceAll(RegExp(r'[*#_`~>|]'), '')
        .replaceAll(RegExp(r'^\s*[-•]\s*', multiLine: true), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<void> _toggleListen() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    // Stop the voice reply first so the microphone does not hear it.
    await _stopSpeaking();
    final bool ok = await _speech.initialize();
    if (!ok) {
      _snack('মাইক্রোফোন চালু করা যাচ্ছে না। অনুমতি দিন।');
      return;
    }
    setState(() => _listening = true);
    await _speech.listen(
      localeId: _sttLocale,
      listenFor: const Duration(seconds: 20),
      pauseFor: const Duration(seconds: 3),
      onResult: (result) {
        final String words = result.recognizedWords;
        _controller.text = words;
        if (result.finalResult && words.trim().isNotEmpty) {
          setState(() => _listening = false);
          _submit(words);
        }
      },
    );
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  List<Plan> get _pending => _plans.where((Plan p) => p.state == 'pending').toList();

  String _classify(String t) {
  final String text = t.toLowerCase();

  if (text.contains('ইমেইল') ||
      text.contains('জিমেইল') ||
      text.contains('gmail')) {
    return 'ইমেইল';
  }

  if (text.contains('ভিডিও') ||
      text.contains('থাম্বনেল') ||
      text.contains('thumbnail') ||
      text.contains('ইউটিউব') ||
      text.contains('youtube') ||
      text.contains('স্ক্রিপ্ট') ||
      text.contains('script') ||
      text.contains('shorts') ||
      text.contains('seo') ||
      text.contains('স্টোরিবোর্ড')) {
    return 'ইউটিউব';
  }

  if (text.contains('মেসেজ') ||
      text.contains('বস') ||
      text.contains('হোয়াটসঅ্যাপ') ||
      text.contains('whatsapp')) {
    return 'হোয়াটসঅ্যাপ';
  }

  if (text.contains('অ্যালার্ম') ||
      text.contains('রিমাইন্ডার') ||
      text.contains('ফোন')) {
    return 'মোবাইল';
  }

  return 'সাধারণ';
}

  // শুধু পাঠানো, বদলানো বা সেট করার কাজেই অনুমোদন লাগবে।
  bool _needsApproval(String t) {
  final String text = t.toLowerCase();

  return RegExp(
    'পাঠাও|সেন্ড|send|publish|প্রকাশ করো|'
    'মুছ|delete|বাতিল|পেমেন্ট|payment',
  ).hasMatch(text);
}

  void _submit(String raw) {
    _stopSpeaking();
    final String text = raw.trim();
    final File? image = _attachment;
    if (text.isEmpty && image == null) return;

    _controller.clear();
    final String prompt = text.isEmpty ? 'এই ছবিটা কী? নির্দেশনা দাও' : text;

    final PhoneAction? action = image == null ? matchAction(prompt) : null;
    final Plan plan = Plan(
      _nextId++,
      prompt,
      action != null ? 'ফোন' : _classify(prompt),
    );

    setState(() {
      _attachment = null;
      _plans.insert(0, plan);
      _tab = plan.category == 'ইউটিউব' ? 3 : 1;
    });

    if (image != null) {
      _runVision(plan, image);
    } else if (action != null) {
      _runAction(plan, action);
    } else if (!_needsApproval(prompt)) {
      _run(plan);
    }
  }

  Future<void> _pickAttachment() async {
    final ImageSource? src = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: kSurface,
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
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;
      setState(() => _attachment = File(picked.path));
    } catch (_) {
      _snack('ছবি নেওয়া যায়নি, আবার চেষ্টা করো');
    }
  }

  Future<void> _runVision(Plan plan, File image) async {
    setState(() {
      plan.state = 'running';
      plan.log = 'ছবি দেখা হচ্ছে…';
    });
    final String result = await VisionService.ask(plan.text, image);
    _finish(plan, result);
  }

        Future<void> _runAction(Plan plan, PhoneAction action) async {
    setState(() {
      plan.state = 'running';
      plan.log = action.label;
    });

    bool ok = false;
    try {
      ok = await launchUrl(
        action.url,
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }

    _finish(
      plan,
      ok
          ? '${action.label}: খোলা হয়েছে।'
          : 'খোলা যায়নি। ইন্টারনেট বা অ্যাপ দেখুন।',
    );
  }

  Future<void> _run(Plan plan) async {
  setState(() {
    plan.state = 'running';
    plan.log = 'AI কাজ করছে…';
  });

  final String role;

  switch (plan.category) {
    case 'ইউটিউব':
      role =
          'তুমি NH AI YouTube Studio-এর দক্ষ সহকারী। '
          'ভিডিও আইডিয়া, সম্পূর্ণ স্ক্রিপ্ট, SEO, '
          'Title, Thumbnail Concept, Storyboard, '
          'Shorts এবং Production Plan তৈরি করবে। '
          'সবকিছু সহজ বাংলায় সাজিয়ে দেবে। '
          'Thumbnail চাইলে Design Concept, Text, '
          'Composition, Background, Lighting এবং '
          'Image Generation Prompt দেবে। '
          'মনে রাখবে, এই অ্যাপে এখনো সরাসরি Image '
          'Rendering যুক্ত নেই। ছবি তৈরি হয়েছে বলে '
          'দাবি করবে না।';

      break;

    case 'ইমেইল':
      role =
          'তুমি একজন দক্ষ Email Assistant। '
          'ইমেইল লেখা, উত্তর তৈরি এবং ইমেইল '
          'সারাংশ তৈরি করবে। Gmail সংযুক্ত না থাকলে '
          'ইমেইল পাঠানো বা পড়া হয়েছে বলে দাবি করবে না।';

      break;

    case 'হোয়াটসঅ্যাপ':
      role =
          'তুমি একজন WhatsApp Message Assistant। '
          'ব্যবহারকারীর জন্য সুন্দর মেসেজ তৈরি করবে। '
          'WhatsApp সংযুক্ত না থাকলে মেসেজ পাঠানো '
          'হয়েছে বলে দাবি করবে না।';

      break;

    case 'মোবাইল':
      role =
          'তুমি Android Phone Assistant। '
          'ফোনের কাজ, সেটিংস, অ্যালার্ম ও রিমাইন্ডার '
          'সম্পর্কে সাহায্য করবে। সরাসরি পরিবর্তন '
          'করতে না পারলে ধাপে ধাপে নির্দেশনা দেবে।';

      break;

    default:
      role =
          'তুমি NH AI Agent। ব্যবহারকারীর প্রশ্ন '
          'ও কাজ বুদ্ধিমত্তার সাথে সমাধান করবে। '
          'বাস্তবে যা করতে পারবে না, সেটি সম্পন্ন '
          'হয়েছে বলে দাবি করবে না।';
  }

  final String result = await AiService.ask(
    '$role\n\n'
    'ব্যবহারকারীর কাজ:\n'
    '${plan.text}',
  );

  _finish(plan, result);
}

  void _finish(Plan plan, String result) {
    if (!mounted) return;
    setState(() {
      plan.state = 'done';
      plan.log = result;
    });
    final String short = result.length > 120 ? '${result.substring(0, 120)}…' : result;
    NotifyService.show(plan.id, 'NHAI Agent: কাজ শেষ', short);
    if (_speakReplies) {
      _tts.speak(_cleanForSpeech(result));
    }
  }

  void _cancel(Plan plan) {
    setState(() {
      plan.state = 'cancelled';
      plan.log = 'বাতিল করা হয়েছে';
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = <Widget>[
      _buildHome(),
      _buildActivity(),
      _buildOperations(),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _header(),
            Expanded(child: IndexedStack(index: _tab, children: pages)),
            _composer(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (int i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_rounded), label: 'ড্যাশবোর্ড'),
          NavigationDestination(icon: Icon(Icons.history_rounded), label: 'রিপোর্ট'),
          NavigationDestination(icon: Icon(Icons.inventory_2_rounded), label: 'অপারেশন'),
        ],
      ),
    );
  }

  Widget _header() {
    final int count = _pending.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kAccentA, kAccentB]),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: kAccentA.withOpacity(0.28), blurRadius: 20, offset: const Offset(0, 6))],
            ),
            child: const Text('NH', style: TextStyle(color: Color(0xFF07101B), fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: -1)),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('NH AI 2.0', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 0.3)),
                SizedBox(height: 2),
                Text('FUTURE VISION  •  AI AGENT', style: TextStyle(fontSize: 9, color: kMuted, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          if (count > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: kWarn, borderRadius: BorderRadius.circular(999)),
              child: Text('$count', style: const TextStyle(color: kBg, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  Widget _composer() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_attachment != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(_attachment!, width: 56, height: 56, fit: BoxFit.cover),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'ছবি যুক্ত হয়েছে। নির্দেশনা লিখুন বা সরাসরি পাঠান',
                    style: TextStyle(color: kMuted, fontSize: 12),
                  ),
                ),
                IconButton(
                  onPressed: () => setState(() => _attachment = null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          child: Row(
            children: [
              IconButton(
                onPressed: _pickAttachment,
                tooltip: 'ছবি যোগ করুন',
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _submit,
                  decoration: InputDecoration(
                    hintText: _listening ? 'শুনছি…' : 'একটি কমান্ড লিখুন বা বলুন…',
                    filled: true,
                    fillColor: kSurface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(999),
                      borderSide: const BorderSide(color: kBorder),
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: _toggleListen,
                tooltip: 'কথা বলুন',
                icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? kWarn : null),
              ),
              IconButton(
                onPressed: () {
                  setState(() => _speakReplies = !_speakReplies);
                  if (!_speakReplies) _stopSpeaking();
                },
                tooltip: 'উত্তর শোনানো',
                icon: Icon(_speakReplies ? Icons.volume_up_outlined : Icons.volume_off_outlined),
              ),
              IconButton.filled(
                onPressed: () => _submit(_controller.text),
                icon: const Icon(Icons.arrow_upward),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHome() {
    final List<Plan> recent = _plans.take(3).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF25275A), Color(0xFF142B43), Color(0xFF102A32)]),
            border: Border.all(color: kAccentA.withOpacity(0.35)),
            boxShadow: [BoxShadow(color: kAccentA.withOpacity(0.12), blurRadius: 28, offset: const Offset(0, 10))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(width: 8, height: 8, decoration: const BoxDecoration(color: kAccentB, shape: BoxShape.circle)),
                const SizedBox(width: 8),
                const Text('YOUR AI COMPANION', style: TextStyle(fontSize: 10, color: kAccentB, letterSpacing: 1.7, fontWeight: FontWeight.w800)),
                const Spacer(),
                const Icon(Icons.auto_awesome_rounded, color: Color(0xFFD8D4FF), size: 20),
              ]),
              const SizedBox(height: 18),
              const Text('চিন্তা থেকে কাজ—\nসব এক জায়গায়।', style: TextStyle(fontSize: 25, height: 1.22, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
              const SizedBox(height: 8),
              const Text('NH AI 2.0 is ready to assist you.', style: TextStyle(color: Color(0xFFC0CBE0), fontSize: 12)),
              const SizedBox(height: 18),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _heroBadge(Icons.mic_rounded, 'VOICE'),
                _heroBadge(Icons.visibility_rounded, 'VISION'),
                _heroBadge(Icons.bolt_rounded, 'SMART AI'),
              ]),
            ],
          ),
        ),
        _label('অপেক্ষমাণ অনুমোদন'),
        if (_pending.isEmpty) _empty('কোনো অপেক্ষমাণ অনুমোদন নেই') else ..._pending.map(_planCard),
        _label('সাম্প্রতিক'),
        if (recent.isEmpty) _empty('এখনো কিছু করা হয়নি') else ...recent.map(_planCard),
        _label('দ্রুত কমান্ড'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final String c in ['আজকের 86 আইটেম দেখাও', 'ওয়্যারহাউস অর্ডার খুলে দাও', 'সাপ্তাহিক রোস্টার দেখাও'])
              ActionChip(label: Text(c), onPressed: () => _submit(c)),
          ],
        ),
      ],
    );
  }

  Widget _heroBadge(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white.withOpacity(0.12)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: const Color(0xFFD8D4FF)),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 9, letterSpacing: 0.7, fontWeight: FontWeight.w800)),
      ]),
    );
  }

  Widget _buildOperations() {
    Widget tile(String title, String subtitle, IconData icon, Widget page) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: kSurface,
          border: Border.all(color: kBorder),
          borderRadius: BorderRadius.circular(20),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Container(
            width: 46, height: 46,
            decoration: BoxDecoration(color: kAccentA.withOpacity(0.14), borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: kAccentB),
          ),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(subtitle, style: const TextStyle(color: kMuted, fontSize: 12)),
          trailing: const Icon(Icons.chevron_right, color: kMuted),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page)),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        const Text('কোম্পানি অপারেশন', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 5),
        const Text('দৈনিক কাজ, আইটেম, 86 এবং টিম ম্যানেজমেন্ট', style: TextStyle(color: kMuted, fontSize: 12)),
        const SizedBox(height: 18),
        tile('CK Order', 'Section → Brand → Items', Icons.shopping_cart_outlined, const SharedListPage(initialPage: 'CK')),
        tile('Warehouse Order', 'Section → Brand → Items', Icons.warehouse_rounded, const SharedListPage(initialPage: 'WH')),
        tile('Running Low', 'শুধু Stock on Hand আপডেট', Icons.inventory_2_outlined, const SharedListPage(initialPage: 'RL')),
        tile('86 Items', 'Section → Brand → Items, live timer', Icons.block_rounded, const SharedListPage(initialPage: '86')),
        tile('Weekly Roster', 'সাপ্তাহিক ডিউটি, অফ এবং AI সাজেশন', Icons.calendar_month_rounded, const RosterPage()),
        tile('86 Alert Numbers', 'ম্যানেজারের অ্যালার্ট নম্বর', Icons.notifications_active_rounded, const NotifyNumbersPage()),
        tile('Roster Print Preview', 'রোস্টার প্রিন্ট বা শেয়ার', Icons.print_rounded, const RosterPrintPage()),
        tile('AI Operations Assistant', 'কথা বলে বা লিখে অর্ডার আপডেট', Icons.smart_toy_rounded, const AiCommandPage()),
        tile('Document Scanner', 'ডকুমেন্ট স্ক্যান করে PDF শেয়ার', Icons.document_scanner_rounded, const DocScannerPage()),
      ],
    );
  }

  Widget _buildActivity() {
    if (_plans.isEmpty) {
      return _empty('এখনো কোনো কমান্ড দেওয়া হয়নি');
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: _plans.map(_planCard).toList(),
    );
  }

  Widget _buildCategory(String title, List<String> commands) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      children: [
        _label(title),
        for (final String c in commands)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: kSurface,
              border: Border.all(color: kBorder),
              borderRadius: BorderRadius.circular(18),
            ),
            child: ListTile(
              title: Text(c),
              trailing: const Icon(Icons.arrow_forward_ios, size: 14, color: kMuted),
              onTap: () => _submit(c),
            ),
          ),
      ],
    );
  }

  Widget _planCard(Plan plan) {
    final bool pending = plan.state == 'pending';
    String statusText = 'বাতিল';
    if (plan.state == 'pending') {
      statusText = 'অনুমোদন দরকার';
    } else if (plan.state == 'running') {
      statusText = 'চলছে';
    } else if (plan.state == 'done') {
      statusText = 'সম্পন্ন';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface,
        border: Border.all(color: pending ? kWarn : kBorder),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(plan.text, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
              Text(statusText, style: TextStyle(fontSize: 11, color: pending ? kWarn : kMuted)),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(
            plan.log.isEmpty ? plan.category : plan.log,
            style: const TextStyle(fontSize: 14, color: kMuted, height: 1.6),
          ),
          if (pending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _cancel(plan),
                    child: const Text('বাতিল'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _run(plan),
                    child: const Text('চালাও'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w600),
      ),
    );
  }

  Widget _empty(String text) {
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Center(child: Text(text, style: const TextStyle(color: kMuted))),
    );
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:url_launcher/url_launcher.dart';

import 'actions.dart';
import 'ai_command.dart';
import 'ai_service.dart';
import 'doc_scanner.dart';
import 'notify.dart';
import 'roster.dart';
import 'shared_list.dart';
import 'vision_service.dart';

void main() {
  runApp(const NhAiAgentApp());
}

const Color kBg = Color(0xFFF5F7FB);
const Color kSurface = Color(0xFFFFFFFF);
const Color kBorder = Color(0xFFE6EBF2);
const Color kMuted = Color(0xFF718096);
const Color kAccentA = Color(0xFF315CEB);
const Color kAccentB = Color(0xFF17B897);
const Color kWarn = Color(0xFFE89A28);
const Color kInk = Color(0xFF17243A);

class NhAiAgentApp extends StatelessWidget {
  const NhAiAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NH AI 2.0',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: kBg,
        colorScheme: const ColorScheme.light(primary: kAccentA, secondary: kAccentB, surface: kSurface),
        appBarTheme: const AppBarTheme(backgroundColor: kBg, foregroundColor: kInk, elevation: 0),
        cardTheme: CardThemeData(color: kSurface, elevation: 0, surfaceTintColor: Colors.transparent),
        navigationBarTheme: NavigationBarThemeData(backgroundColor: kSurface, indicatorColor: kAccentA.withValues(alpha: 0.10), labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
        textTheme: ThemeData.light().textTheme.apply(bodyColor: kInk, displayColor: kInk),
        useMaterial3: true,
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
        .replaceAll(RegExp(r'^\s*[-\u2022]\s*', multiLine: true), '')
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
      _snack('Microphone is not available. Please allow it.');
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

    if (text.contains('email') || text.contains('gmail') || text.contains('mail')) {
      return 'Email';
    }
    if (text.contains('order') || text.contains('অর্ডার') || text.contains('86') || text.contains('stock')) {
      return 'Orders';
    }
    if (text.contains('roster') || text.contains('duty') || text.contains('ডিউটি')) {
      return 'Roster';
    }
    if (text.contains('whatsapp') || text.contains('হোয়াটসঅ্যাপ')) {
      return 'WhatsApp';
    }
    if (text.contains('phone') || text.contains('ফোন')) {
      return 'Phone';
    }
    return 'General';
  }

  // Only read commands are auto-run. Sending or deleting asks first.
  bool _needsApproval(String t) {
    final String text = t.toLowerCase();

    return RegExp(
      'send|publish|delete|remove|pay|payment|\u09aa\u09be\u09a0\u09be\u0993|\u09b8\u09c7\u09a8\u09cd\u09a1|'
      '\u09ae\u09c1\u099b|\u09ac\u09be\u09a4\u09bf\u09b2|\u09aa\u09c7\u09ae\u09c7\u09a8\u09cd\u099f',
    ).hasMatch(text);
  }

  void _submit(String raw) {
    _stopSpeaking();
    final String text = raw.trim();
    final File? image = _attachment;
    if (text.isEmpty && image == null) return;

    _controller.clear();
    final String prompt = text.isEmpty ? 'What is in this picture? Give instructions.' : text;

    final PhoneAction? action = image == null ? matchAction(prompt) : null;
    final Plan plan = Plan(
      _nextId++,
      prompt,
      action != null ? 'Phone' : _classify(prompt),
    );

    setState(() {
      _attachment = null;
      _plans.insert(0, plan);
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
              title: const Text('Camera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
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
      _snack('Could not get the picture, please try again');
    }
  }

  Future<void> _runVision(Plan plan, File image) async {
    setState(() {
      plan.state = 'running';
      plan.log = 'Looking at the picture...';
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
          ? '${action.label}: opened.'
          : 'Could not open. Check the internet or the app.',
    );
  }

  Future<void> _run(Plan plan) async {
    setState(() {
      plan.state = 'running';
      plan.log = 'AI is working...';
    });

    const String role =
        'You are NH AI Agent, a helpful assistant for a restaurant team. '
        'Answer in clear Bengali unless the user writes in English. Keep answers short and practical.';

    final String result = await AiService.ask(
      '$role\n\nUser request:\n${plan.text}',
    );

    _finish(plan, result);
  }

  void _finish(Plan plan, String result) {
    if (!mounted) return;
    setState(() {
      plan.state = 'done';
      plan.log = result;
    });
    final String short = result.length > 120 ? '${result.substring(0, 120)}...' : result;
    NotifyService.show(plan.id, 'NHAI Agent: done', short);
    if (_speakReplies) {
      _tts.speak(_cleanForSpeech(result));
    }
  }

  void _cancel(Plan plan) {
    setState(() {
      plan.state = 'cancelled';
      plan.log = 'Cancelled';
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = _tab == 0
        ? SafeArea(
            bottom: false,
            child: Column(
              children: [
                _header(),
                Expanded(child: _buildHome()),
                _composer(),
              ],
            ),
          )
        : _pageFor(_tab);

    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        elevation: 8,
        selectedIndex: _tab,
        onDestinationSelected: (int i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.inventory_2_outlined), label: 'Orders'),
          NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: 'Roster'),
          NavigationDestination(icon: Icon(Icons.smart_toy_outlined), label: 'AI'),
          NavigationDestination(icon: Icon(Icons.build_outlined), label: 'Tools'),
        ],
      ),
    );
  }

  Widget _pageFor(int i) {
    switch (i) {
      case 1:
        return const SharedListPage();
      case 2:
        return const RosterPage();
      case 3:
        return const AiCommandPage();
      default:
        return const DocScannerPage();
    }
  }

  Widget _header() {
    final int count = _pending.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [kAccentA, kAccentB], begin: Alignment.topLeft, end: Alignment.bottomRight),
              borderRadius: BorderRadius.circular(15),
              boxShadow: [BoxShadow(color: kAccentA.withValues(alpha: .18), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            child: const Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 25),
          ),
          const SizedBox(width: 12),
          const Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('NH AI 2.0', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kInk, letterSpacing: -.4)),
              SizedBox(height: 2),
              Text('SMART OPERATIONS ASSISTANT', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: kMuted, letterSpacing: 1.15)),
            ],
          )),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(color: const Color(0xFFEAF8F3), borderRadius: BorderRadius.circular(30)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 7, height: 7, decoration: const BoxDecoration(color: kAccentB, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              const Text('ACTIVE', style: TextStyle(color: Color(0xFF138A70), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .5)),
            ]),
          ),
          if (count > 0) ...[
            const SizedBox(width: 8),
            Container(padding: const EdgeInsets.all(8), decoration: const BoxDecoration(color: Color(0xFFFFF3DF), shape: BoxShape.circle), child: Text('$count', style: const TextStyle(color: Color(0xFFB7791F), fontWeight: FontWeight.w800, fontSize: 12))),
          ],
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
                    'Picture attached. Type a question or send it as it is.',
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
                tooltip: 'Attach picture',
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  textInputAction: TextInputAction.send,
                  onSubmitted: _submit,
                  decoration: InputDecoration(
                    hintText: _listening ? 'Listening...' : 'Type or speak a command...',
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
                tooltip: 'Speak',
                icon: Icon(_listening ? Icons.mic : Icons.mic_none, color: _listening ? kWarn : null),
              ),
              IconButton(
                onPressed: () {
                  setState(() => _speakReplies = !_speakReplies);
                  if (!_speakReplies) _stopSpeaking();
                },
                tooltip: 'Voice reply',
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
    final int completed = _plans.where((Plan p) => p.state == 'done').length;
    final int waiting = _pending.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
      children: [
        Container(
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF1C3156), Color(0xFF294E82), Color(0xFF247E83)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(25),
            boxShadow: [BoxShadow(color: const Color(0xFF244A75).withValues(alpha: .18), blurRadius: 22, offset: const Offset(0, 10))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), borderRadius: BorderRadius.circular(30)), child: const Text('YOUR WORKSPACE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.4))),
            const SizedBox(height: 15),
            const Text('Everything under\none smart workspace.', style: TextStyle(color: Colors.white, fontSize: 24, height: 1.16, fontWeight: FontWeight.w800, letterSpacing: -.5)),
            const SizedBox(height: 9),
            Text('Manage operations, team schedules and daily tasks with NH AI.', style: TextStyle(color: Colors.white.withValues(alpha: .78), fontSize: 12, height: 1.5)),
            const SizedBox(height: 19),
            Row(children: [
              _heroMetric('TOTAL TASKS', '${_plans.length}'),
              const SizedBox(width: 24),
              _heroMetric('COMPLETED', '$completed'),
              const SizedBox(width: 24),
              _heroMetric('WAITING', '$waiting'),
            ]),
          ]),
        ),
        const SizedBox(height: 22),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Quick access', style: TextStyle(fontSize: 17, color: kInk, fontWeight: FontWeight.w800, letterSpacing: -.3)),
          Text('DAILY TOOLS', style: TextStyle(fontSize: 9, color: kMuted, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
        ]),
        const SizedBox(height: 12),
        GridView.count(
          crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          crossAxisSpacing: 11, mainAxisSpacing: 11, childAspectRatio: 1.62,
          children: [
            _quickTile(Icons.inventory_2_rounded, 'Orders & 86', 'Stock and item updates', const Color(0xFFEAF0FF), const Color(0xFF315CEB), () => setState(() => _tab = 1)),
            _quickTile(Icons.calendar_month_rounded, 'Team roster', 'Weekly duty schedule', const Color(0xFFE7F8F3), const Color(0xFF159B7D), () => setState(() => _tab = 2)),
            _quickTile(Icons.auto_awesome_rounded, 'AI assistant', 'Ask and manage tasks', const Color(0xFFF0EBFF), const Color(0xFF7655D9), () => setState(() => _tab = 3)),
            _quickTile(Icons.document_scanner_rounded, 'Smart tools', 'Scan and manage files', const Color(0xFFFFF3E4), const Color(0xFFD58A27), () => setState(() => _tab = 4)),
          ],
        ),
        const SizedBox(height: 22),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Needs attention', style: TextStyle(fontSize: 17, color: kInk, fontWeight: FontWeight.w800)),
          if (waiting > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: const Color(0xFFFFF3DF), borderRadius: BorderRadius.circular(20)), child: Text('$waiting pending', style: const TextStyle(color: Color(0xFFB7791F), fontSize: 10, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 8),
        if (_pending.isEmpty) _empty('You are all caught up. No pending approvals.') else ..._pending.map(_planCard),
        const SizedBox(height: 12),
        const Text('Recent activity', style: TextStyle(fontSize: 17, color: kInk, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        if (recent.isEmpty) _empty('Your recent activity will appear here.') else ...recent.map(_planCard),
      ],
    );
  }

  Widget _heroMetric(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(value, style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
    const SizedBox(height: 2),
    Text(label, style: TextStyle(color: Colors.white.withValues(alpha: .68), fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: .8)),
  ]);

  Widget _quickTile(IconData icon, String title, String subtitle, Color tint, Color accent, VoidCallback onTap) => Material(
    color: kSurface, borderRadius: BorderRadius.circular(19),
    child: InkWell(borderRadius: BorderRadius.circular(19), onTap: onTap, child: Container(
      padding: const EdgeInsets.all(13), decoration: BoxDecoration(borderRadius: BorderRadius.circular(19), border: Border.all(color: kBorder)),
      child: Row(children: [
        Container(width: 39, height: 39, decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: accent, size: 21)),
        const SizedBox(width: 10), Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kInk, fontWeight: FontWeight.w800, fontSize: 12)),
          const SizedBox(height: 4), Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 9, height: 1.3)),
        ])),
      ]),
    )),
  );

  Widget _planCard(Plan plan) {
    final bool pending = plan.state == 'pending';
    String statusText = 'Cancelled';
    if (plan.state == 'pending') {
      statusText = 'Needs approval';
    } else if (plan.state == 'running') {
      statusText = 'Running';
    } else if (plan.state == 'done') {
      statusText = 'Done';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kSurface,
        border: Border.all(color: pending ? const Color(0xFFF2D6A5) : kBorder),
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: const Color(0xFF23395B).withValues(alpha: .035), blurRadius: 12, offset: const Offset(0, 4))],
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
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: () => _run(plan),
                    child: const Text('Run'),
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

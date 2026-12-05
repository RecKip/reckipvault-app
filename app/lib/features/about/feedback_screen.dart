import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../cloud/cloud_config.dart';
import '../../core/settings.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

/// Send feedback, an idea, a problem or a question to the RecKip team.
class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  static const _kinds = [
    ('feedback', 'Feedback', Icons.chat_bubble_rounded, Color(0xFF534AB7)),
    ('idea', 'Idea', Icons.lightbulb_rounded, Color(0xFFBA7517)),
    ('problem', 'Problem', Icons.bug_report_rounded, Color(0xFFC52828)),
    ('question', 'Question', Icons.help_rounded, Color(0xFF185FA5)),
  ];

  String _kind = 'feedback';
  late final _name = TextEditingController(text: Settings.instance.userName);
  late final _email = TextEditingController(text: Settings.instance.userEmail);
  final _message = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final message = _message.text.trim();
    final email = _email.text.trim();
    if (message.isEmpty) return setState(() => _error = 'Write a message before sending.');
    if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      return setState(() => _error = 'Check the email address, or leave it empty.');
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    String clip(String s, int n) => s.length > n ? s.substring(0, n) : s;
    try {
      final res = await http.post(
        Uri.parse('https://firestore.googleapis.com/v1/projects/${CloudConfig.projectId}/databases/(default)/documents/feedback?key=${CloudConfig.apiKey}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'fields': {
            'kind': {'stringValue': _kind},
            'name': {'stringValue': clip(_name.text.trim(), 100)},
            'email': {'stringValue': clip(email, 200)},
            'message': {'stringValue': clip(message, 2000)},
            'source': {'stringValue': 'app'},
            'createdAt': {'timestampValue': DateTime.now().toUtc().toIso8601String()},
          },
        }),
      );
      if (res.statusCode >= 300) throw Exception('status ${res.statusCode}');
      setState(() => _sent = true);
    } catch (_) {
      setState(() => _error = 'Couldn\'t send right now. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final kind = _kinds.firstWhere((k) => k.$1 == _kind);
    return Scaffold(
      appBar: AppBar(title: const Text('Feedback & contact')),
      body: PageBody(children: [
        ColorHero(
          color: kind.$4,
          icon: kind.$3,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_sent ? 'Thanks, your message was sent' : 'Tell us what you think',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              _sent
                  ? 'We read every message. If you left an email, we\'ll reply there.'
                  : 'Ideas, problems and questions all help make RecKip Vault better. Don\'t include passwords or document numbers.',
              style: TextStyle(color: c.muted, fontSize: 13.5),
            ),
          ]),
        ),
        if (_sent) ...[
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton.icon(
              onPressed: () => setState(() {
                _sent = false;
                _message.clear();
              }),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Send another'),
            ),
          ),
        ] else ...[
          const SectionLabel('What is it about?'),
          LayoutBuilder(builder: (context, box) {
            final cols = box.maxWidth < 420 ? 2 : 4;
            final w = (box.maxWidth - 10 * (cols - 1)) / cols;
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final k in _kinds)
                SizedBox(
                  width: w,
                  height: 64,
                  child: Material(
                    color: k.$1 == _kind ? k.$4.withValues(alpha: 0.14) : c.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: k.$1 == _kind ? k.$4 : c.line, width: k.$1 == _kind ? 2 : 1),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => setState(() => _kind = k.$1),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(k.$3, color: k.$4, size: 22),
                        const SizedBox(width: 8),
                        Text(k.$2, style: TextStyle(fontWeight: FontWeight.w600, color: c.ink)),
                      ]),
                    ),
                  ),
                ),
            ]);
          }),
          const SectionLabel('Your message'),
          TextField(
            controller: _message,
            minLines: 5,
            maxLines: 10,
            maxLength: 2000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(hintText: 'What would you like to tell us?'),
          ),
          const SizedBox(height: 10),
          TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name (optional)')),
          const SizedBox(height: 10),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email for a reply (optional)'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: c.bad, fontWeight: FontWeight.w500)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.send_rounded, size: 20),
            label: Text(_sending ? 'Sending…' : 'Send message'),
          ),
        ],
      ]),
    );
  }
}

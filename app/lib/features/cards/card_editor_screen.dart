import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';
import 'business_card_view.dart';

const cardThemes = ['#1F2A44', '#111111', '#534AB7', '#0F6E56', '#7A1F3D', '#185FA5', '#854F0B', '#FFFFFF'];

/// Create (profileId) or edit (cardId) a business card, with a live preview.
class CardEditorScreen extends ConsumerStatefulWidget {
  const CardEditorScreen({super.key, this.profileId, this.cardId}) : assert(profileId != null || cardId != null);
  final String? profileId;
  final String? cardId;

  @override
  ConsumerState<CardEditorScreen> createState() => _CardEditorScreenState();
}

class _CardEditorScreenState extends ConsumerState<CardEditorScreen> {
  final _form = GlobalKey<FormState>();
  final _c = <String, TextEditingController>{
    for (final k in ['label', 'full_name', 'job_title', 'company', 'department', 'mobile', 'phone', 'email', 'website', 'linkedin', 'address', 'tagline'])
      k: TextEditingController(),
  };
  String _theme = cardThemes.first;
  String? _logoPath;
  Uint8List? _newLogo;
  String? _newLogoName;
  String? _profileId;
  bool _loaded = false;
  bool _busy = false;

  bool get _isEdit => widget.cardId != null;

  @override
  void initState() {
    super.initState();
    _profileId = widget.profileId;
    _c['label']!.text = 'Work';
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _fillFromCard(BusinessCard b) {
    if (_loaded) return;
    _loaded = true;
    _profileId = b.profileId;
    final m = b.toEditable();
    for (final e in _c.entries) {
      e.value.text = (m[e.key] as String?) ?? '';
    }
    _theme = b.themeColor;
    _logoPath = b.logoPath;
  }

  void _fillFromProfile(Profile p) {
    if (_loaded) return;
    _loaded = true;
    _c['full_name']!.text = p.fullName;
  }

  BusinessCard _draft() => BusinessCard(
        id: widget.cardId ?? BusinessCard.draftId,
        profileId: _profileId ?? '',
        label: _c['label']!.text,
        fullName: _c['full_name']!.text,
        jobTitle: _c['job_title']!.text,
        company: _c['company']!.text,
        department: _c['department']!.text,
        mobile: _c['mobile']!.text,
        phone: _c['phone']!.text,
        email: _c['email']!.text,
        website: _c['website']!.text,
        linkedin: _c['linkedin']!.text,
        address: _c['address']!.text,
        tagline: _c['tagline']!.text,
        themeColor: _theme,
        textColor: contrastText(_theme),
        logoPath: _logoPath,
      );

  Future<void> _pickLogo() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.image, withData: true);
    final f = res?.files.firstOrNull;
    if (f?.bytes == null) return;
    if (f!.bytes!.length > 2 * 1024 * 1024) {
      if (mounted) showError(context, 'Use a logo under 2 MB.');
      return;
    }
    setState(() {
      _newLogo = f.bytes;
      _newLogoName = f.name;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final repo = ref.read(cardsRepoProvider);
    try {
      if (_newLogo != null) {
        _logoPath = await repo.uploadLogo(_profileId!, _newLogoName ?? 'logo.png', _newLogo!);
      }
      final draft = _draft();
      if (_isEdit) {
        await repo.update(widget.cardId!, draft);
        refreshAll(ref);
        if (mounted) context.pop();
      } else {
        final created = await repo.create(draft);
        refreshAll(ref);
        if (mounted) context.pushReplacement('/cards/${created.id}');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final c = ref.watch(cardProvider(widget.cardId!));
      if (c.hasValue) _fillFromCard(c.value!);
      if (!c.hasValue) return Scaffold(appBar: AppBar(), body: AsyncView(value: c, builder: (_) => const SizedBox()));
    } else if (_profileId != null) {
      final p = ref.watch(profileProvider(_profileId!)).valueOrNull;
      if (p != null) _fillFromProfile(p);
    }

    Widget field(String key, String label,
            {TextInputType? type, int maxLines = 1, bool required = false, String? hint, TextCapitalization cap = TextCapitalization.none}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
            controller: _c[key],
            keyboardType: type,
            maxLines: maxLines,
            textCapitalization: cap,
            decoration: InputDecoration(labelText: label, hintText: hint),
            onChanged: (_) => setState(() {}), // live preview
            validator: required ? (v) => (v == null || v.trim().isEmpty) ? 'Required' : null : null,
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit card' : 'New business card'),
        actions: [TextButton(onPressed: _busy ? null : _save, child: const Text('Save'))],
      ),
      body: Form(
        key: _form,
        child: PageBody(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            LayoutBuilder(builder: (context, box) {
              final design = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                BusinessCardView(card: _draft(), logoBytes: _newLogo),
                const SizedBox(height: 16),
                Text('Colour', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  for (final t in cardThemes)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _theme = t),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: hexColor(t),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _theme == t ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.outlineVariant,
                            width: _theme == t ? 3 : 1,
                          ),
                        ),
                      ),
                    ),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  OutlinedButton.icon(
                    onPressed: _pickLogo,
                    icon: const Icon(Icons.image_outlined),
                    label: Text(_newLogo != null || _logoPath != null ? 'Change logo' : 'Add logo'),
                  ),
                  if (_newLogo != null || _logoPath != null)
                    TextButton(
                      onPressed: () => setState(() {
                        _newLogo = null;
                        _logoPath = null;
                      }),
                      child: const Text('Remove'),
                    ),
                ]),
              ]);
              final form = FieldGrid(gap: 12, children: [
                field('label', 'Card name', hint: 'Work, Personal…', cap: TextCapitalization.words),
                field('full_name', 'Full name', required: true, cap: TextCapitalization.words),
                field('job_title', 'Job title', cap: TextCapitalization.words),
                field('company', 'Company', cap: TextCapitalization.words),
                field('department', 'Department', cap: TextCapitalization.words),
                field('mobile', 'Mobile', type: TextInputType.phone, hint: '+1 555 010 0100'),
                field('phone', 'Office phone', type: TextInputType.phone),
                field('email', 'Email', type: TextInputType.emailAddress),
                field('website', 'Website', type: TextInputType.url, hint: 'example.com'),
                field('linkedin', 'LinkedIn', type: TextInputType.url, hint: 'linkedin.com/in/…'),
                field('address', 'Address', maxLines: 2),
                field('tagline', 'About / tagline', maxLines: 2, hint: 'Shown on the back of the wallet pass'),
              ]);
              if (box.maxWidth < 860) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [design, const SizedBox(height: 16), form]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 480, child: design),
                const SizedBox(width: 32),
                Expanded(child: form),
              ]);
            }),
          ],
        ),
      ),
    );
  }
}

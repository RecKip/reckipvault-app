import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/date_field.dart';
import '../../widgets/photo_picker.dart';
import '../../widgets/ui.dart';

const relationships = ['Self', 'Spouse', 'Child', 'Parent', 'Sibling', 'Grandparent', 'Relative', 'Friend', 'Other'];
const bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
const genders = ['Male', 'Female', 'Other'];

/// Create (profileId == null) or edit a person or a group.
class ProfileFormScreen extends ConsumerStatefulWidget {
  const ProfileFormScreen({super.key, this.profileId, this.group = false});
  final String? profileId;

  /// Start a new profile as a group (Home, Business…).
  final bool group;

  @override
  ConsumerState<ProfileFormScreen> createState() => _ProfileFormScreenState();
}

class _ProfileFormScreenState extends ConsumerState<ProfileFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _emergency = TextEditingController();
  final _notes = TextEditingController();
  late bool _isGroup = widget.group;
  String? _relationship;
  String? _gender;
  String? _blood;
  String _groupType = 'Home';
  Set<String> _members = {};
  DateTime? _dob;
  String? _avatarPath;
  Uint8List? _newPhoto;
  String _newPhotoName = 'photo.jpg';
  bool _removePhoto = false;
  bool _loaded = false;
  bool _busy = false;

  bool get _isEdit => widget.profileId != null;

  @override
  void dispose() {
    _name.dispose();
    _emergency.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _fill(Profile p) {
    if (_loaded) return;
    _loaded = true;
    _isGroup = p.isGroup;
    _name.text = p.fullName;
    _emergency.text = p.emergencyContact ?? '';
    _notes.text = p.notes ?? '';
    _relationship = p.relationship;
    _gender = p.gender;
    _blood = p.bloodGroup;
    _dob = p.dateOfBirth;
    _groupType = p.groupType ?? 'Home';
    _members = p.memberIds.toSet();
    _avatarPath = p.avatarPath;
  }

  String? _nz(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _pickPhoto() async {
    final choice = await choosePhoto(context, canRemove: _newPhoto != null || (_avatarPath != null && !_removePhoto));
    if (!mounted || choice == null) return;
    setState(() {
      switch (choice) {
        case PhotoPicked(:final name, :final bytes):
          _newPhoto = bytes;
          _newPhotoName = name;
          _removePhoto = false;
        case PhotoRemoved():
          _newPhoto = null;
          _removePhoto = true;
      }
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final values = _isGroup
        ? Profile.editable(fullName: _name.text, notes: _nz(_notes.text), kind: 'group', groupType: _groupType, memberIds: _members.toList())
        : Profile.editable(
            fullName: _name.text,
            relationship: _relationship,
            dateOfBirth: _dob,
            gender: _gender,
            bloodGroup: _blood,
            emergencyContact: _nz(_emergency.text),
            notes: _nz(_notes.text),
          );
    final repo = ref.read(profilesRepoProvider);
    try {
      final id = _isEdit ? widget.profileId! : (await repo.create(values)).id;
      if (_isEdit) await repo.update(id, values);
      if (_newPhoto != null) {
        await repo.setAvatar(id, _newPhotoName, _newPhoto!);
      } else if (_removePhoto) {
        await repo.removeAvatar(id);
      }
      refreshAll(ref);
      if (!mounted) return;
      _isEdit ? context.pop() : context.pushReplacement('/profiles/$id');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _avatar(BuildContext context) {
    final c = context.c;
    const r = 48.0;
    Widget inner;
    if (_newPhoto != null) {
      inner = CircleAvatar(radius: r, backgroundImage: MemoryImage(_newPhoto!));
    } else if (_avatarPath != null && !_removePhoto) {
      final bytes = ref.watch(avatarProvider(_avatarPath!)).valueOrNull;
      inner = CircleAvatar(radius: r, backgroundColor: c.surface2, backgroundImage: bytes == null ? null : MemoryImage(bytes));
    } else {
      inner = CircleAvatar(
        radius: r,
        backgroundColor: c.accentSoft,
        child: _isGroup
            ? Icon(groupIcon(_groupType), size: 44, color: c.accent)
            : Icon(Icons.person_rounded, size: 48, color: c.accent),
      );
    }
    return EditableAvatar(onTap: _pickPhoto, child: inner);
  }

  @override
  Widget build(BuildContext context) {
    if (_isEdit) {
      final p = ref.watch(profileProvider(widget.profileId!));
      if (p.hasValue) _fill(p.value!);
      if (!p.hasValue) return Scaffold(appBar: AppBar(), body: AsyncView(value: p, builder: (_) => const SizedBox()));
    }
    final c = context.c;
    final people = (ref.watch(profilesProvider).valueOrNull ?? const <Profile>[])
        .where((p) => !p.isGroup && p.id != widget.profileId)
        .toList();

    Widget card(List<Widget> children) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(radius), border: Border.all(color: c.line)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        );

    final title = _isEdit ? (_isGroup ? 'Edit group' : 'Edit person') : (_isGroup ? 'New group' : 'Add person');
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40), padding: const EdgeInsets.symmetric(horizontal: 16)),
              onPressed: _busy ? null : _save,
              child: const Text('Save'),
            ),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: PageBody(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
          children: [
            if (!_isEdit) ...[
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Person'), icon: Icon(Icons.person_rounded)),
                  ButtonSegment(value: true, label: Text('Group'), icon: Icon(Icons.workspaces_rounded)),
                ],
                selected: {_isGroup},
                onSelectionChanged: (v) => setState(() => _isGroup = v.first),
              ),
              const SizedBox(height: 8),
              Text(
                _isGroup
                    ? 'For shared things like your home, a business or a family car: bills, deeds, insurance and more.'
                    : 'Someone whose documents you keep: you, family, anyone you look after.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 13),
              ),
              const SizedBox(height: 18),
            ],
            _avatar(context),
            const SizedBox(height: 20),
            if (_isGroup) ...[
              card([
                FieldGrid(children: [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Group name', hintText: 'Our home, Family business…'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                  ),
                  _Dropdown(label: 'Type', value: _groupType, items: groupTypes, onChanged: (v) => setState(() => _groupType = v ?? 'Home')),
                ]),
              ]),
              SectionLabel('Members', trailing: Text('${_members.length}', style: TextStyle(color: c.muted, fontWeight: FontWeight.w600))),
              if (people.isEmpty)
                card([Text('Add people first, then choose who shares this group.', style: TextStyle(color: c.muted))])
              else
                Group(children: [
                  for (final p in people)
                    AppRow(
                      leading: PersonAvatar(profile: p, radius: 18),
                      title: p.fullName,
                      subtitle: p.label,
                      trailing: Checkbox(
                        value: _members.contains(p.id),
                        onChanged: (on) => setState(() => on == true ? _members.add(p.id) : _members.remove(p.id)),
                      ),
                      onTap: () => setState(() => _members.contains(p.id) ? _members.remove(p.id) : _members.add(p.id)),
                    ),
                ]),
              const SectionLabel('Notes'),
              card([TextFormField(controller: _notes, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Notes'))]),
            ] else
              card([
                FieldGrid(children: [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(labelText: 'Full name'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                  ),
                  _Dropdown(label: 'Relationship', value: _relationship, items: relationships, onChanged: (v) => setState(() => _relationship = v)),
                  DateField(label: 'Date of birth', value: _dob, onChanged: (d) => setState(() => _dob = d), lastDate: DateTime.now()),
                  _Dropdown(label: 'Gender', value: _gender, items: genders, onChanged: (v) => setState(() => _gender = v)),
                  _Dropdown(label: 'Blood group', value: _blood, items: bloodGroups, onChanged: (v) => setState(() => _blood = v)),
                  TextFormField(
                    controller: _emergency,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(labelText: 'Emergency contact', hintText: 'Name and phone'),
                  ),
                  TextFormField(controller: _notes, minLines: 2, maxLines: 6, decoration: const InputDecoration(labelText: 'Notes')),
                ]),
              ]),
          ],
        ),
      ),
    );
  }
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({required this.label, required this.value, required this.items, required this.onChanged});
  final String label;
  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        value: items.contains(value) ? value : null,
        decoration: InputDecoration(labelText: label),
        items: [for (final i in items) DropdownMenuItem(value: i, child: Text(i))],
        onChanged: onChanged,
      );
}

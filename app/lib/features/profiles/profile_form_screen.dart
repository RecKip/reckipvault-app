import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../../widgets/date_field.dart';

const relationships = ['Self', 'Spouse', 'Child', 'Parent', 'Sibling', 'Grandparent', 'Relative', 'Friend', 'Other'];
const bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];
const genders = ['Male', 'Female', 'Other'];

/// Create (profileId == null) or edit a person.
class ProfileFormScreen extends ConsumerStatefulWidget {
  const ProfileFormScreen({super.key, this.profileId});
  final String? profileId;

  @override
  ConsumerState<ProfileFormScreen> createState() => _ProfileFormScreenState();
}

class _ProfileFormScreenState extends ConsumerState<ProfileFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _emergency = TextEditingController();
  final _notes = TextEditingController();
  String? _relationship;
  String? _gender;
  String? _blood;
  DateTime? _dob;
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
    _name.text = p.fullName;
    _emergency.text = p.emergencyContact ?? '';
    _notes.text = p.notes ?? '';
    _relationship = p.relationship;
    _gender = p.gender;
    _blood = p.bloodGroup;
    _dob = p.dateOfBirth;
  }

  String? _nz(String s) => s.trim().isEmpty ? null : s.trim();

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final values = Profile.editable(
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
      if (_isEdit) {
        await repo.update(widget.profileId!, values);
        refreshAll(ref);
        if (mounted) context.pop();
      } else {
        final p = await repo.create(values);
        refreshAll(ref);
        if (mounted) context.pushReplacement('/profiles/${p.id}');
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
      final p = ref.watch(profileProvider(widget.profileId!));
      if (p.hasValue) _fill(p.value!);
      if (!p.hasValue) {
        return Scaffold(appBar: AppBar(), body: AsyncView(value: p, builder: (_) => const SizedBox()));
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit person' : 'Add person'),
        actions: [
          TextButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Full name'),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
            ),
            const SizedBox(height: 12),
            _Dropdown(label: 'Relationship', value: _relationship, items: relationships, onChanged: (v) => setState(() => _relationship = v)),
            const SizedBox(height: 12),
            DateField(label: 'Date of birth', value: _dob, onChanged: (d) => setState(() => _dob = d), lastDate: DateTime.now()),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _Dropdown(label: 'Gender', value: _gender, items: genders, onChanged: (v) => setState(() => _gender = v))),
              const SizedBox(width: 12),
              Expanded(child: _Dropdown(label: 'Blood group', value: _blood, items: bloodGroups, onChanged: (v) => setState(() => _blood = v))),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emergency,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Emergency contact', hintText: 'Name and phone'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notes,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Notes'),
            ),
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

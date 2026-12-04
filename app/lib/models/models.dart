import 'package:intl/intl.dart';

DateTime? _date(dynamic v) => v == null ? null : DateTime.parse(v as String);
String? _iso(DateTime? d) => d == null ? null : DateFormat('yyyy-MM-dd').format(d);

/// A person whose records are kept (you, spouse, child, parent...).
/// Group types for shared records (a home, a business, a shared car…).
const groupTypes = ['Home', 'Family', 'Business', 'Vehicle', 'Property', 'Other'];

/// A person whose records are kept (you, spouse, child, parent…), or a
/// group for shared things (your home, a business) with optional members.
class Profile {
  final String id;
  final String ownerId;
  final String fullName;
  final String? relationship;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? bloodGroup;
  final String? avatarPath;
  final String? emergencyContact;
  final String? notes;

  /// 'person' or 'group'.
  final String kind;
  final String? groupType;
  final List<String> memberIds;

  /// Set when this profile came from someone else's share file.
  final String? sharedBy;
  final DateTime? sharedAt;
  bool get isShared => sharedBy != null;

  const Profile({
    required this.id,
    required this.ownerId,
    required this.fullName,
    this.relationship,
    this.dateOfBirth,
    this.gender,
    this.bloodGroup,
    this.avatarPath,
    this.emergencyContact,
    this.notes,
    this.kind = 'person',
    this.groupType,
    this.memberIds = const [],
    this.sharedBy,
    this.sharedAt,
  });

  bool get isGroup => kind == 'group';

  /// "Self", "Spouse"… for people; "Home", "Business"… for groups.
  String get label => isGroup ? (groupType ?? 'Group') : (relationship ?? 'Person');

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';
    return (first + last).toUpperCase();
  }

  factory Profile.fromMap(Map<String, dynamic> m) => Profile(
        id: m['id'] as String,
        ownerId: m['owner_id'] as String,
        fullName: m['full_name'] as String,
        relationship: m['relationship'] as String?,
        dateOfBirth: _date(m['date_of_birth']),
        gender: m['gender'] as String?,
        bloodGroup: m['blood_group'] as String?,
        avatarPath: m['avatar_path'] as String?,
        emergencyContact: m['emergency_contact'] as String?,
        notes: m['notes'] as String?,
        kind: (m['kind'] as String?) ?? 'person',
        groupType: m['group_type'] as String?,
        memberIds: ((m['member_ids'] as List?) ?? const []).cast<String>(),
        sharedBy: m['shared_by'] as String?,
        sharedAt: m['shared_at'] == null ? null : DateTime.tryParse(m['shared_at'] as String)?.toLocal(),
      );

  /// Editable columns only (id/owner are set by the repository).
  static Map<String, dynamic> editable({
    required String fullName,
    String? relationship,
    DateTime? dateOfBirth,
    String? gender,
    String? bloodGroup,
    String? emergencyContact,
    String? notes,
    String kind = 'person',
    String? groupType,
    List<String> memberIds = const [],
  }) =>
      {
        'full_name': fullName.trim(),
        'relationship': relationship,
        'date_of_birth': _iso(dateOfBirth),
        'gender': gender,
        'blood_group': bloodGroup,
        'emergency_contact': emergencyContact,
        'notes': notes,
        'kind': kind,
        'group_type': groupType,
        'member_ids': memberIds,
      };
}

/// One field in a category's template.
class FieldDef {
  final String key;
  final String label;
  final String type; // text | multiline | number | date | select | secret | phone
  final List<String> options;

  const FieldDef({required this.key, required this.label, required this.type, this.options = const []});

  bool get isSecret => type == 'secret';

  Map<String, dynamic> toMap() => {
        'key': key,
        'label': label,
        'type': type,
        if (options.isNotEmpty) 'options': options,
      };

  factory FieldDef.fromMap(Map<String, dynamic> m) => FieldDef(
        key: m['key'] as String,
        label: m['label'] as String,
        type: (m['type'] as String?) ?? 'text',
        options: ((m['options'] as List?) ?? const []).cast<String>(),
      );
}

class Category {
  final String id;
  final String key;
  final String name;
  final String icon;
  final String color;
  final List<FieldDef> fields;

  /// Types with a "Date" field list newest first by default (e.g. medical records).
  bool get datedRecords => fields.any((f) => f.key == 'record_date');
  final int sortOrder;

  /// What the record's main date means here: "Card expiry", "Next due date"…
  final String expiryLabel;
  final bool builtIn;

  Map<String, dynamic> toMap() => {
        'id': id,
        'key': key,
        'name': name,
        'icon': icon,
        'color': color,
        'sort_order': sortOrder,
        'expiry_label': expiryLabel,
        'built_in': builtIn,
        'field_schema': [for (final f in fields) f.toMap()],
      };

  /// Short verb for lists and alerts: "Due", "Renews", "Expires".
  String get dateVerb {
    final l = expiryLabel.toLowerCase();
    if (l.contains('due') || l.contains('deadline')) return 'Due';
    if (l.contains('renew')) return 'Renews';
    if (l.contains('valid')) return 'Valid until';
    return 'Expires';
  }

  const Category({
    required this.id,
    required this.key,
    required this.name,
    required this.icon,
    required this.color,
    required this.fields,
    required this.sortOrder,
    this.expiryLabel = 'Expiry date',
    this.builtIn = false,
  });

  factory Category.fromMap(Map<String, dynamic> m) => Category(
        id: m['id'] as String,
        key: m['key'] as String,
        name: m['name'] as String,
        icon: m['icon'] as String,
        color: m['color'] as String,
        sortOrder: (m['sort_order'] as num).toInt(),
        expiryLabel: (m['expiry_label'] as String?) ?? 'Expiry date',
        builtIn: (m['built_in'] as bool?) ?? false,
        fields: ((m['field_schema'] as List?) ?? const [])
            .map((e) => FieldDef.fromMap(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// A stored item: a passport, a lab report, a car registration...
/// (Named VaultRecord because `Record` is a built-in Dart type.)
class VaultRecord {
  final String id;
  final String profileId;
  final String categoryId;
  final String title;
  final Map<String, dynamic> fields;
  final List<String> tags;
  final DateTime? issueDate;
  final DateTime? expiryDate;
  final List<int> remindDays;
  final bool isSensitive;
  final String? notes;
  final DateTime updatedAt;

  /// Your own order on a profile / in a record type (null = not placed yet).
  final int? sortIndex;
  final int? catSortIndex;

  /// Starred: shown above the other records.
  final bool pinned;

  /// Reminders on (default). Off for past records you only keep for reference.
  final bool remind;

  /// Has a date you asked to be reminded about.
  bool get remindsMe => remind && expiryDate != null;

  /// Present when the query joined the profile.
  final String? profileName;

  const VaultRecord({
    required this.id,
    required this.profileId,
    required this.categoryId,
    required this.title,
    required this.fields,
    required this.tags,
    required this.remindDays,
    required this.isSensitive,
    required this.updatedAt,
    this.sortIndex,
    this.catSortIndex,
    this.pinned = false,
    this.remind = true,
    this.issueDate,
    this.expiryDate,
    this.notes,
    this.profileName,
  });

  /// When this record happened (a visit, a report…): its "Date" field, else the issue date.
  DateTime? get recordDate => DateTime.tryParse('${fields['record_date'] ?? ''}') ?? issueDate;

  int? get daysLeft {
    if (expiryDate == null) return null;
    final today = DateTime.now();
    final t = DateTime(today.year, today.month, today.day);
    return expiryDate!.difference(t).inDays;
  }

  factory VaultRecord.fromMap(Map<String, dynamic> m) {
    final prof = m['profiles'];
    return VaultRecord(
      id: m['id'] as String,
      profileId: m['profile_id'] as String,
      categoryId: m['category_id'] as String,
      title: m['title'] as String,
      fields: Map<String, dynamic>.from((m['fields'] as Map?) ?? const {}),
      tags: ((m['tags'] as List?) ?? const []).cast<String>(),
      issueDate: _date(m['issue_date']),
      expiryDate: _date(m['expiry_date']),
      remindDays: ((m['remind_days'] as List?) ?? const []).map((e) => (e as num).toInt()).toList(),
      isSensitive: (m['is_sensitive'] as bool?) ?? false,
      notes: m['notes'] as String?,
      updatedAt: DateTime.parse(m['updated_at'] as String),
      sortIndex: (m['sort_index'] as num?)?.toInt(),
      catSortIndex: (m['cat_sort_index'] as num?)?.toInt(),
      pinned: m['pinned'] == true,
      remind: m['remind'] != false,
      profileName: (m['profile_name'] as String?) ?? (prof is Map ? prof['full_name'] as String? : null),
    );
  }

  static Map<String, dynamic> editable({
    required String profileId,
    required String categoryId,
    required String title,
    required Map<String, dynamic> fields,
    DateTime? issueDate,
    DateTime? expiryDate,
    List<int> remindDays = const [30, 7, 1],
    bool remind = true,
    bool isSensitive = false,
    String? notes,
    List<String> tags = const [],
  }) =>
      {
        'profile_id': profileId,
        'category_id': categoryId,
        'title': title.trim(),
        'fields': fields,
        'issue_date': _iso(issueDate),
        'expiry_date': _iso(expiryDate),
        'remind_days': remindDays,
        'remind': remind,
        'is_sensitive': isSensitive,
        'notes': notes,
        'tags': tags,
      };
}

class Attachment {
  final String id;
  final String recordId;
  final String profileId;
  final String storagePath;
  final String fileName;
  final String? mimeType;
  final int? sizeBytes;
  final DateTime createdAt;

  const Attachment({
    required this.id,
    required this.recordId,
    required this.profileId,
    required this.storagePath,
    required this.fileName,
    required this.createdAt,
    this.mimeType,
    this.sizeBytes,
  });

  bool get isImage => (mimeType ?? '').startsWith('image/');
  bool get isPdf => mimeType == 'application/pdf';

  String get sizeLabel {
    final b = sizeBytes ?? 0;
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory Attachment.fromMap(Map<String, dynamic> m) => Attachment(
        id: m['id'] as String,
        recordId: m['record_id'] as String,
        profileId: m['profile_id'] as String,
        storagePath: m['storage_path'] as String,
        fileName: m['file_name'] as String,
        mimeType: m['mime_type'] as String?,
        sizeBytes: (m['size_bytes'] as num?)?.toInt(),
        createdAt: DateTime.parse(m['created_at'] as String),
      );
}


/// Free-form note. Can be personal, about a person, or about a record,
/// and can carry a reminder date/time.
class Note {
  final String id;
  final String ownerId;
  final String? profileId;
  final String? recordId;
  final String title;
  final String body;
  final String? color;
  final bool isPinned;
  final DateTime? remindAt;
  final bool isDone;
  final DateTime updatedAt;
  final String? profileName;

  const Note({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.body,
    required this.isPinned,
    required this.isDone,
    required this.updatedAt,
    this.profileId,
    this.recordId,
    this.color,
    this.remindAt,
    this.profileName,
  });

  String get displayTitle => title.trim().isNotEmpty
      ? title.trim()
      : body.trim().split('\n').first;

  bool get hasOpenReminder => remindAt != null && !isDone;

  factory Note.fromMap(Map<String, dynamic> m) {
    final prof = m['profiles'];
    return Note(
      id: m['id'] as String,
      ownerId: m['owner_id'] as String,
      profileId: m['profile_id'] as String?,
      recordId: m['record_id'] as String?,
      title: (m['title'] as String?) ?? '',
      body: (m['body'] as String?) ?? '',
      color: m['color'] as String?,
      isPinned: (m['is_pinned'] as bool?) ?? false,
      remindAt: m['remind_at'] == null ? null : DateTime.parse(m['remind_at'] as String).toLocal(),
      isDone: (m['is_done'] as bool?) ?? false,
      updatedAt: DateTime.parse(m['updated_at'] as String),
      profileName: (m['profile_name'] as String?) ?? (prof is Map ? prof['full_name'] as String? : null),
    );
  }

  static Map<String, dynamic> editable({
    required String title,
    required String body,
    String? profileId,
    String? recordId,
    String? color,
    bool isPinned = false,
    DateTime? remindAt,
    bool isDone = false,
  }) =>
      {
        'title': title.trim(),
        'body': body.trim(),
        'profile_id': profileId,
        'record_id': recordId,
        'color': color,
        'is_pinned': isPinned,
        'remind_at': remindAt?.toUtc().toIso8601String(),
        'is_done': isDone,
      };
}

/// A business card for a person (work, personal...). Shareable as QR/vCard
/// and as an Apple Wallet / Google Wallet pass.
class BusinessCard {
  final String id;
  final String profileId;
  final String label;
  final String fullName;
  final String? jobTitle;
  final String? company;
  final String? department;
  final String? phone;
  final String? mobile;
  final String? email;
  final String? website;
  final String? address;
  final String? linkedin;
  final String? tagline;
  final String themeColor;
  final String textColor;
  final String? logoPath;

  const BusinessCard({
    required this.id,
    required this.profileId,
    required this.label,
    required this.fullName,
    required this.themeColor,
    required this.textColor,
    this.jobTitle,
    this.company,
    this.department,
    this.phone,
    this.mobile,
    this.email,
    this.website,
    this.address,
    this.linkedin,
    this.tagline,
    this.logoPath,
  });

  /// Unsaved card used for the live preview in the editor.
  static const draftId = '';

  factory BusinessCard.fromMap(Map<String, dynamic> m) => BusinessCard(
        id: m['id'] as String,
        profileId: m['profile_id'] as String,
        label: (m['label'] as String?) ?? 'Work',
        fullName: m['full_name'] as String,
        jobTitle: m['job_title'] as String?,
        company: m['company'] as String?,
        department: m['department'] as String?,
        phone: m['phone'] as String?,
        mobile: m['mobile'] as String?,
        email: m['email'] as String?,
        website: m['website'] as String?,
        address: m['address'] as String?,
        linkedin: m['linkedin'] as String?,
        tagline: m['tagline'] as String?,
        themeColor: (m['theme_color'] as String?) ?? '#1F2A44',
        textColor: (m['text_color'] as String?) ?? '#FFFFFF',
        logoPath: m['logo_path'] as String?,
      );

  Map<String, dynamic> toEditable() => {
        'profile_id': profileId,
        'label': label.trim().isEmpty ? 'Work' : label.trim(),
        'full_name': fullName.trim(),
        'job_title': _n(jobTitle),
        'company': _n(company),
        'department': _n(department),
        'phone': _n(phone),
        'mobile': _n(mobile),
        'email': _n(email),
        'website': _n(website),
        'address': _n(address),
        'linkedin': _n(linkedin),
        'tagline': _n(tagline),
        'theme_color': themeColor,
        'text_color': textColor,
        'logo_path': logoPath,
      };

  static String? _n(String? v) => v == null || v.trim().isEmpty ? null : v.trim();
}

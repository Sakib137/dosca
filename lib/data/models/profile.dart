/// Persisted family member profile stored in SQLite (`profiles` table).
class Profile {
  const Profile({
    this.id,
    required this.name,
    this.relation = 'Self',
  });

  static const int defaultProfileId = 1;

  final int? id;
  final String name;
  final String relation;

  factory Profile.fromMap(Map<String, Object?> map) {
    final rawName = (map['name'] as String? ?? 'Self').trim();
    final rawRelation = (map['relation'] as String? ?? 'Self').trim();
    return Profile(
      id: map['id'] as int?,
      name: rawName.isEmpty ? 'Self' : rawName,
      relation: rawRelation.isEmpty ? 'Self' : rawRelation,
    );
  }

  Map<String, Object?> toMap() {
    final trimmedName = name.trim();
    final trimmedRelation = relation.trim();
    return {
      if (id != null) 'id': id,
      'name': trimmedName.isEmpty ? 'Self' : trimmedName,
      'relation': trimmedRelation.isEmpty ? 'Self' : trimmedRelation,
    };
  }

  Profile copyWith({
    int? id,
    String? name,
    String? relation,
  }) {
    return Profile(
      id: id ?? this.id,
      name: name ?? this.name,
      relation: relation ?? this.relation,
    );
  }
}

class TagModel {
  final int? id;
  final String name;
  final int? typeId;
  final String? typeName;
  final int? videoCount;

  TagModel({
    this.id,
    required this.name,
    this.typeId,
    this.typeName,
    this.videoCount,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'type_id': typeId ?? 1,
    };
  }

  /// Everything, including the joined type name and video count.
  /// Used by the network server (toMap() only has the table's columns).
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'type_id': typeId ?? 1,
      'type_name': typeName,
      'video_count': videoCount,
    };
  }

  factory TagModel.fromMap(Map<String, dynamic> map) {
    return TagModel(
      id: map['id'],
      name: map['name'],
      typeId: map['type_id'],
      typeName: map['type_name'],
      videoCount: map['video_count'],
    );
  }

  TagModel copyWith({
    int? id,
    String? name,
    int? typeId,
    String? typeName,
    int? videoCount,
  }) {
    return TagModel(
      id: id ?? this.id,
      name: name ?? this.name,
      typeId: typeId ?? this.typeId,
      typeName: typeName ?? this.typeName,
      videoCount: videoCount ?? this.videoCount,
    );
  }
}

class VideoModel {
  final int? id;
  final String path;
  final String title;
  final String? duration;
  final String? thumbnail;

  /// File size in bytes (null until the metadata is read).
  final int? size;

  /// Video resolution in pixels (null until the metadata is read).
  final int? width;
  final int? height;

  VideoModel({
    this.id,
    required this.path,
    required this.title,
    this.duration,
    this.thumbnail,
    this.size,
    this.width,
    this.height,
  });

  /// The shorter side of the frame, e.g. 1080 for both 1920x1080 and
  /// 1080x1920, so vertical and horizontal videos compare fairly.
  int? get qualityPixels {
    if (width == null || height == null || width! <= 0 || height! <= 0) return null;
    return width! < height! ? width! : height!;
  }

  /// "4K", "1080p", "720p"... or null when unknown.
  String? get qualityLabel {
    final q = qualityPixels;
    if (q == null) return null;
    if (q >= 2000) return '4K';
    if (q >= 1400) return '1440p';
    if (q >= 1000) return '1080p';
    if (q >= 700) return '720p';
    if (q >= 470) return '480p';
    if (q >= 350) return '360p';
    return '${q}p';
  }

  bool get needsMetadata => size == null || width == null || height == null;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'path': path,
      'title': title,
      'duration': duration,
      'thumbnail': thumbnail,
      'size': size,
      'width': width,
      'height': height,
    };
  }

  factory VideoModel.fromMap(Map<String, dynamic> map) {
    return VideoModel(
      id: map['id'],
      path: map['path'],
      title: map['title'],
      duration: map['duration'],
      thumbnail: map['thumbnail'],
      size: (map['size'] as num?)?.toInt(),
      width: (map['width'] as num?)?.toInt(),
      height: (map['height'] as num?)?.toInt(),
    );
  }

  VideoModel copyWith({
    int? id,
    String? path,
    String? title,
    String? duration,
    String? thumbnail,
    int? size,
    int? width,
    int? height,
  }) {
    return VideoModel(
      id: id ?? this.id,
      path: path ?? this.path,
      title: title ?? this.title,
      duration: duration ?? this.duration,
      thumbnail: thumbnail ?? this.thumbnail,
      size: size ?? this.size,
      width: width ?? this.width,
      height: height ?? this.height,
    );
  }
}

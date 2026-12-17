import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_colors.dart';
import '../core/utils/format.dart';
import '../data/models/video_model.dart';
import 'network_provider.dart';
import 'video_provider.dart';

enum VideoSortField { defaultOrder, title, size, length, quality }

extension VideoSortFieldInfo on VideoSortField {
  String get label => switch (this) {
        VideoSortField.defaultOrder => 'Default',
        VideoSortField.title => 'Name',
        VideoSortField.size => 'Size',
        VideoSortField.length => 'Length',
        VideoSortField.quality => 'Quality',
      };

  IconData get icon => switch (this) {
        VideoSortField.defaultOrder => Icons.sort_rounded,
        VideoSortField.title => Icons.sort_by_alpha_rounded,
        VideoSortField.size => Icons.sd_storage_outlined,
        VideoSortField.length => Icons.timer_outlined,
        VideoSortField.quality => Icons.high_quality_outlined,
      };

  /// What "descending" means for this field, shown in the menu.
  String directionLabel(bool descending) => switch (this) {
        VideoSortField.defaultOrder => '',
        VideoSortField.title => descending ? 'Z → A' : 'A → Z',
        VideoSortField.size => descending ? 'Largest first' : 'Smallest first',
        VideoSortField.length => descending ? 'Longest first' : 'Shortest first',
        VideoSortField.quality => descending ? 'Best first' : 'Lowest first',
      };
}

@immutable
class VideoSort {
  final VideoSortField field;
  final bool descending;
  const VideoSort(this.field, {this.descending = true});

  bool get isDefault => field == VideoSortField.defaultOrder;

  /// Returns a sorted copy. Videos without the value (not scanned yet)
  /// always go to the end, whatever the direction.
  List<VideoModel> apply(List<VideoModel> videos) {
    if (isDefault) return videos;
    if (field == VideoSortField.title) {
      final list = [...videos]
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      return descending ? list.reversed.toList() : list;
    }
    num? key(VideoModel v) => switch (field) {
          VideoSortField.size => v.size,
          VideoSortField.length => parseDurationString(v.duration)?.inMilliseconds,
          VideoSortField.quality => v.qualityPixels,
          _ => null,
        };
    final indexed = [for (var i = 0; i < videos.length; i++) (i, videos[i], key(videos[i]))];
    indexed.sort((a, b) {
      final ka = a.$3, kb = b.$3;
      if (ka == null && kb == null) return a.$1.compareTo(b.$1);
      if (ka == null) return 1;
      if (kb == null) return -1;
      final c = descending ? kb.compareTo(ka) : ka.compareTo(kb);
      if (c != 0) return c;
      // Same quality: bigger file usually means better bitrate.
      if (field == VideoSortField.quality) {
        final sa = a.$2.size ?? 0, sb = b.$2.size ?? 0;
        final s = descending ? sb.compareTo(sa) : sa.compareTo(sb);
        if (s != 0) return s;
      }
      return a.$1.compareTo(b.$1);
    });
    return [for (final e in indexed) e.$2];
  }
}

/// One sort choice shared by every video grid (Library, search, tag feeds),
/// remembered between launches.
class VideoSortNotifier extends StateNotifier<VideoSort> {
  VideoSortNotifier() : super(const VideoSort(VideoSortField.defaultOrder)) {
    _load();
  }

  static const _fieldKey = 'video_sort_field';
  static const _descKey = 'video_sort_desc';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_fieldKey);
    final field = VideoSortField.values.where((f) => f.name == name).firstOrNull;
    if (field != null && mounted) {
      state = VideoSort(field, descending: prefs.getBool(_descKey) ?? true);
    }
  }

  Future<void> set(VideoSort sort) async {
    state = sort;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_fieldKey, sort.field.name);
    await prefs.setBool(_descKey, sort.descending);
  }
}

final videoSortProvider =
    StateNotifierProvider<VideoSortNotifier, VideoSort>((ref) => VideoSortNotifier());

/// Reads size/resolution for videos scanned before those were stored.
/// Runs on the device that owns the files (not in client mode).
Future<void> backfillVideoInfo(ProviderContainer container) async {
  if (container.read(networkStateProvider).isClient) return;
  final updated = await container.read(videoScannerServiceProvider).refreshAllDurations();
  if (updated > 0) container.invalidate(allVideosProvider);
}

/// App-bar button that opens the sort menu.
class SortButton extends ConsumerWidget {
  const SortButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = ref.watch(videoSortProvider);
    return PopupMenuButton<VideoSortField>(
      tooltip: sort.isDefault ? 'Sort' : 'Sorted by ${sort.field.label.toLowerCase()}',
      icon: Badge(
        isLabelVisible: !sort.isDefault,
        smallSize: 8,
        backgroundColor: AppColors.primary,
        child: Icon(
          sort.isDefault ? Icons.sort_rounded : sort.field.icon,
          color: AppColors.primary,
        ),
      ),
      onSelected: (field) {
        final notifier = ref.read(videoSortProvider.notifier);
        if (field == sort.field && !sort.isDefault) {
          // Picking the active field again flips the direction.
          notifier.set(VideoSort(field, descending: !sort.descending));
        } else {
          // Names read best A→Z; numbers biggest/longest/best first.
          notifier.set(VideoSort(field, descending: field != VideoSortField.title));
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem<VideoSortField>(
          enabled: false,
          height: 32,
          child: Text('Sort by', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        for (final f in VideoSortField.values)
          PopupMenuItem<VideoSortField>(
            value: f,
            child: Row(
              children: [
                Icon(f.icon,
                    size: 20,
                    color: f == sort.field ? AppColors.primary : AppColors.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        f.label,
                        style: TextStyle(
                          fontWeight: f == sort.field ? FontWeight.bold : FontWeight.normal,
                          color: f == sort.field ? AppColors.primary : null,
                        ),
                      ),
                      if (f == sort.field && !sort.isDefault)
                        Text(
                          '${f.directionLabel(sort.descending)} · tap to flip',
                          style: const TextStyle(fontSize: 11, color: AppColors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (f == sort.field && !sort.isDefault)
                  Icon(
                    sort.descending ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

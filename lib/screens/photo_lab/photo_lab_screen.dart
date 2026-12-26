import 'dart:async';
import 'dart:io';
import 'package:fc_native_video_thumbnail/fc_native_video_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import '../../models/chat_models.dart';
import '../../models/ennvo_user.dart';
import '../../models/photo_lab_item.dart';
import '../../services/chat_service.dart';
import '../../services/device_media_saver.dart';
import '../../services/media_upload_service.dart';
import '../../services/photo_lab_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../utils/ennvo_formatters.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_icons.dart';
import '../../widgets/ennvo_media_image.dart';

/// Fast, lag-free 2-column masonry grid reusable across Photo Lab,
/// "More like this", Profile Photo Lab tab, and Saved Photos (offline).
class PhotoLabMasonryGrid extends StatelessWidget {
  final List<PhotoLabItem> items;
  final void Function(PhotoLabItem item) onTapItem;
  final void Function(PhotoLabItem item)? onLongPressItem;
  final bool showFooter;
  final EdgeInsetsGeometry padding;

  const PhotoLabMasonryGrid({
    super.key,
    required this.items,
    required this.onTapItem,
    this.onLongPressItem,
    this.showFooter = true,
    this.padding = const EdgeInsets.fromLTRB(12, 6, 12, 24),
  });

  @override
  Widget build(BuildContext context) {
    final left = <PhotoLabItem>[];
    final right = <PhotoLabItem>[];
    double leftWeight = 0;
    double rightWeight = 0;

    for (final it in items) {
      final cardHeightWeight = (1.0 / it.aspectRatio) + (showFooter ? 0.24 : 0.04);
      if (leftWeight <= rightWeight) {
        left.add(it);
        leftWeight += cardHeightWeight;
      } else {
        right.add(it);
        rightWeight += cardHeightWeight;
      }
    }

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                for (final it in left)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _PhotoLabTile(
                      item: it,
                      showFooter: showFooter,
                      onTap: () => onTapItem(it),
                      onLongPress: onLongPressItem != null ? () => onLongPressItem!(it) : null,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              children: [
                for (final it in right)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _PhotoLabTile(
                      item: it,
                      showFooter: showFooter,
                      onTap: () => onTapItem(it),
                      onLongPress: onLongPressItem != null ? () => onLongPressItem!(it) : null,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _parseDominantColor(String hex, bool isDark) {
  final fallback = isDark ? const Color(0xFF151C2C) : const Color(0xFFE9EEF6);
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length != 6) return fallback;
  final parsed = int.tryParse(clean, radix: 16);
  if (parsed == null) return fallback;
  return Color(0xFF000000 | parsed).withValues(alpha: isDark ? 0.45 : 0.22);
}

class _PhotoLabTile extends StatelessWidget {
  final PhotoLabItem item;
  final bool showFooter;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _PhotoLabTile({
    required this.item,
    required this.showFooter,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final placeholderBg = _parseDominantColor(item.dominantColor, isDark);

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: AspectRatio(
              aspectRatio: item.aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: placeholderBg),
                  EnnvoMediaImage(
                    source: item.gridImageUrl,
                    fit: BoxFit.cover,
                    memCacheWidth: 420,
                    placeholder: (_) => ColoredBox(color: placeholderBg),
                    errorWidget: (_) => ColoredBox(
                      color: placeholderBg,
                      child: Icon(Icons.image_outlined, color: muted.withValues(alpha: 0.5)),
                    ),
                  ),
                  if (item.isVideo)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.56),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 13),
                            const SizedBox(width: 2),
                            Text(
                              item.formattedDuration.isNotEmpty ? item.formattedDuration : 'Video',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (item.isUserUpload)
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: EnnvoColors.primaryBlue.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: const Text(
                          'Community',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (showFooter) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Row(
                children: [
                  EnnvoAvatar(
                    imageUrl: item.authorAvatar,
                    fallbackName: item.authorName,
                    radius: 9.5,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: fg.withValues(alpha: 0.88),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<int>(
                    valueListenable: PhotoLabService.instance.savedVersion,
                    builder: (_, __, ___) {
                      final saved = PhotoLabService.instance.isSaved(item.id);
                      if (!saved) return const SizedBox.shrink();
                      return const Icon(
                        Icons.bookmark_rounded,
                        size: 14,
                        color: EnnvoColors.primaryBlue,
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class PhotoLabScreen extends StatefulWidget {
  final EnnvoUser currentUser;
  final void Function(EnnvoUser user)? onOpenProfile;

  const PhotoLabScreen({
    super.key,
    required this.currentUser,
    this.onOpenProfile,
  });

  @override
  State<PhotoLabScreen> createState() => _PhotoLabScreenState();
}

class _PhotoLabScreenState extends State<PhotoLabScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  List<PhotoLabItem> _items = const [];
  List<String> _trending = const [];
  List<PhotoLabSuggestion> _suggestions = const [];
  String _activeQuery = '';
  String _mediaFilter = 'all'; // 'all' | 'photo' | 'video'
  String? _nextCursor;
  bool _loading = true;
  bool _loadingMore = false;
  bool _showSuggestions = false;
  Timer? _suggestDebounce;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _searchCtrl.addListener(_onSearchChanged);
    _searchFocus.addListener(() {
      if (mounted) {
        setState(() => _showSuggestions = _searchFocus.hasFocus);
      }
    });
    _bootstrap();
  }

  @override
  void dispose() {
    _suggestDebounce?.cancel();
    _scrollCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    await PhotoLabService.instance.ensureLocalLoaded();
    unawaited(PhotoLabService.instance.syncSavedFromCloud(widget.currentUser.uid));
    final cached = await PhotoLabService.instance.loadCachedHome();
    if (cached.isNotEmpty && mounted) {
      setState(() {
        _items = cached;
        _loading = false;
      });
    }
    unawaited(_loadTrending());
    await _refresh();
  }

  Future<void> _loadTrending() async {
    final topics = await PhotoLabService.instance.fetchTrendingTopics();
    if (mounted) setState(() => _trending = topics);
  }

  void _onSearchChanged() {
    final q = _searchCtrl.text.trim();
    _suggestDebounce?.cancel();
    if (q.length < 2) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = const []);
      }
      return;
    }
    _suggestDebounce = Timer(const Duration(milliseconds: 190), () async {
      final res = await PhotoLabService.instance.fetchSuggestions(q);
      if (!mounted || _searchCtrl.text.trim() != q) return;
      setState(() {
        _suggestions = res;
        _showSuggestions = _searchFocus.hasFocus;
      });
    });
  }

  Future<void> _runSearch(String query) async {
    final clean = query.trim();
    _searchFocus.unfocus();
    setState(() {
      _activeQuery = clean;
      _searchCtrl.text = clean;
      _showSuggestions = false;
      _loading = true;
      _nextCursor = null;
    });
    if (clean.isNotEmpty) {
      unawaited(PhotoLabService.instance.recordInterest(clean, weight: 2.8));
    }
    final res = await PhotoLabService.instance.search(
      query: clean,
      media: _mediaFilter,
      limit: 26,
    );
    if (!mounted) return;
    setState(() {
      _items = res.items;
      _nextCursor = res.nextCursor;
      _loading = false;
    });
    if (_scrollCtrl.hasClients) {
      _scrollCtrl.jumpTo(0);
    }
  }

  Future<void> _refresh() async {
    final res = _activeQuery.isEmpty
        ? await PhotoLabService.instance.fetchHome(cursor: '0', media: _mediaFilter, refresh: true)
        : await PhotoLabService.instance.search(query: _activeQuery, media: _mediaFilter);
    if (!mounted) return;
    setState(() {
      if (res.items.isNotEmpty || _activeQuery.isNotEmpty) {
        _items = res.items;
      }
      _nextCursor = res.nextCursor;
      _loading = false;
    });
  }

  void _onScroll() {
    if (_loading || _loadingMore || _nextCursor == null || _nextCursor!.isEmpty) return;
    if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 540) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    final cursor = _nextCursor;
    if (cursor == null || cursor.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    final res = _activeQuery.isEmpty
        ? await PhotoLabService.instance.fetchHome(cursor: cursor, media: _mediaFilter)
        : await PhotoLabService.instance.search(
            query: _activeQuery,
            cursor: cursor,
            media: _mediaFilter,
          );
    if (!mounted) return;
    final existingIds = _items.map((e) => e.id).toSet();
    final uniqueNew = res.items.where((e) => existingIds.add(e.id)).toList();
    setState(() {
      _items = [..._items, ...uniqueNew];
      _nextCursor = res.nextCursor;
      _loadingMore = false;
    });
  }

  Future<void> _openUpload() async {
    final uploadedId = await Navigator.of(context).push<String?>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoLabUploadScreen(currentUser: widget.currentUser),
      ),
    );
    if (uploadedId != null && uploadedId.isNotEmpty && mounted) {
      unawaited(_refresh());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Published to Ennvo Photo Lab'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _openDetail(PhotoLabItem item) async {
    unawaited(PhotoLabService.instance.recordInterest(item.title, category: item.category, weight: 2.4));
    final res = await Navigator.of(context).push<String>(
      PageRouteBuilder<String>(
        transitionDuration: const Duration(milliseconds: 180),
        pageBuilder: (_, __, ___) => PhotoLabDetailScreen(
          item: item,
          currentUser: widget.currentUser,
          onOpenProfile: widget.onOpenProfile,
        ),
        transitionsBuilder: (_, anim, __, child) {
          final c = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return FadeTransition(opacity: c, child: child);
        },
      ),
    );
    if (res == 'deleted' && mounted) {
      setState(() {
        _items = _items.where((e) => e.id != item.id).toList();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F8FC);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final fieldBg = isDark ? const Color(0xFF141B29) : Colors.white;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Header + Search Bar + Upload button
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.arrow_back_ios_new_rounded, color: fg, size: 20),
                  ),
                  Expanded(
                    child: Container(
                      height: 44,
                      decoration: BoxDecoration(
                        color: fieldBg,
                        borderRadius: BorderRadius.circular(999),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Icon(Icons.search_rounded, size: 20, color: muted),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              textInputAction: TextInputAction.search,
                              onSubmitted: _runSearch,
                              style: TextStyle(fontSize: 14.5, color: fg),
                              decoration: InputDecoration(
                                hintText: 'Search Ennvo Photo Lab',
                                hintStyle: TextStyle(color: muted, fontSize: 14),
                                border: InputBorder.none,
                                isDense: true,
                              ),
                            ),
                          ),
                          if (_searchCtrl.text.isNotEmpty || _activeQuery.isNotEmpty)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                _searchCtrl.clear();
                                _runSearch('');
                              },
                              icon: Icon(Icons.close_rounded, size: 18, color: muted),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _openUpload,
                    child: Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                        color: EnnvoColors.primaryBlue,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.add_photo_alternate_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ],
              ),
            ),

            // Live rich search suggestions dropdown (with visual thumbnails & quick keywords)
            if (_showSuggestions && (_suggestions.isNotEmpty || _searchCtrl.text.trim().isEmpty))
              Container(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: fieldBg,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.1),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: _suggestions.isNotEmpty
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: _suggestions.take(6).map((s) {
                          return InkWell(
                            onTap: () => _runSearch(s.text),
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              child: Row(
                                children: [
                                  if (s.imageUrl != null)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: SizedBox(
                                        width: 30,
                                        height: 30,
                                        child: EnnvoMediaImage(
                                          source: s.imageUrl!,
                                          fit: BoxFit.cover,
                                          memCacheWidth: 96,
                                        ),
                                      ),
                                    )
                                  else
                                    Container(
                                      width: 30,
                                      height: 30,
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? Colors.white.withValues(alpha: 0.08)
                                            : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Icon(Icons.search_rounded, size: 16, color: muted),
                                    ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Text(
                                      s.text,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: fg,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (s.label.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Text(
                                        s.label,
                                        style: TextStyle(fontSize: 11, color: muted),
                                      ),
                                    ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                                    padding: EdgeInsets.zero,
                                    onPressed: () {
                                      _searchCtrl.value = TextEditingValue(
                                        text: s.text,
                                        selection: TextSelection.collapsed(offset: s.text.length),
                                      );
                                    },
                                    icon: Icon(Icons.north_west_rounded, size: 16, color: muted),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Popular ideas',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: muted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: PhotoLabService.curatedTopics.take(8).map((t) {
                                return GestureDetector(
                                  onTap: () => _runSearch(t),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white.withValues(alpha: 0.08)
                                          : const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      t,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: fg,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
              ),

            // Sleek Media Filter + Curated Aesthetic Keyword Strip
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                children: [
                  for (final entry in const [
                    ('all', 'For You'),
                    ('photo', 'Photos'),
                    ('video', 'Videos'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: GestureDetector(
                        onTap: () {
                          if (_mediaFilter == entry.$1 && _activeQuery.isEmpty) return;
                          setState(() {
                            _mediaFilter = entry.$1;
                            if (_activeQuery.isNotEmpty) {
                              _activeQuery = '';
                              _searchCtrl.clear();
                            }
                            _loading = true;
                          });
                          _refresh();
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: (_mediaFilter == entry.$1 && _activeQuery.isEmpty)
                                ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                : fieldBg,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: (_mediaFilter == entry.$1 && _activeQuery.isEmpty)
                                  ? Colors.transparent
                                  : (isDark
                                      ? Colors.white.withValues(alpha: 0.08)
                                      : const Color(0xFFE2E8F0)),
                            ),
                          ),
                          child: Text(
                            entry.$2,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.1,
                              color: (_mediaFilter == entry.$1 && _activeQuery.isEmpty)
                                  ? (isDark ? const Color(0xFF0F172A) : Colors.white)
                                  : fg,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Container(
                    width: 1,
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    color: isDark ? Colors.white12 : const Color(0xFFDDE3EE),
                  ),
                  for (final topic in (_trending.isNotEmpty ? _trending : PhotoLabService.curatedTopics))
                    Builder(
                      builder: (_) {
                        final active = _activeQuery.toLowerCase() == topic.toLowerCase();
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: GestureDetector(
                            onTap: () => _runSearch(active ? '' : topic),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              padding: const EdgeInsets.symmetric(horizontal: 13),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: active
                                    ? EnnvoColors.primaryBlue
                                    : (isDark
                                        ? Colors.white.withValues(alpha: 0.07)
                                        : Colors.white),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: active
                                      ? EnnvoColors.primaryBlue
                                      : (isDark
                                          ? Colors.white.withValues(alpha: 0.06)
                                          : const Color(0xFFE5EAF2)),
                                ),
                              ),
                              child: Text(
                                topic,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                                  color: active ? Colors.white : fg.withValues(alpha: 0.85),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),

            // Masonry Feed
            Expanded(
              child: RefreshIndicator(
                color: EnnvoColors.primaryBlue,
                onRefresh: _refresh,
                child: CustomScrollView(
                  controller: _scrollCtrl,
                  cacheExtent: 600,
                  physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                  slivers: [
                    if (_activeQuery.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                          child: Text(
                            'Results for "$_activeQuery"',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: muted,
                            ),
                          ),
                        ),
                      ),
                    if (_loading && _items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 80),
                          child: Center(
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: EnnvoColors.primaryBlue,
                            ),
                          ),
                        ),
                      )
                    else if (_items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 80),
                          child: Column(
                            children: [
                              Icon(Icons.auto_awesome_mosaic_outlined, size: 46, color: muted.withValues(alpha: 0.5)),
                              const SizedBox(height: 12),
                              Text(
                                'No visuals found right now',
                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: fg),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Pull to refresh or try a different search.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: muted),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      SliverToBoxAdapter(
                        child: PhotoLabMasonryGrid(
                          items: _items,
                          onTapItem: _openDetail,
                        ),
                      ),
                    if (_loadingMore)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: 28),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PhotoLabDetailScreen extends StatefulWidget {
  final PhotoLabItem item;
  final EnnvoUser currentUser;
  final void Function(EnnvoUser user)? onOpenProfile;

  const PhotoLabDetailScreen({
    super.key,
    required this.item,
    required this.currentUser,
    this.onOpenProfile,
  });

  @override
  State<PhotoLabDetailScreen> createState() => _PhotoLabDetailScreenState();
}

class _PhotoLabDetailScreenState extends State<PhotoLabDetailScreen> {
  List<PhotoLabItem> _related = const [];
  bool _loadingRelated = true;
  bool _downloading = false;
  VideoPlayerController? _videoCtrl;
  bool _videoReady = false;
  bool _videoMuted = false;
  bool _videoFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(PhotoLabService.instance.ensureLocalLoaded());
    _loadRelated();
    if (widget.item.isVideo) {
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    final primary = PhotoLabService.instance.resolvePlayableVideoUrl(widget.item);
    final fallback = PhotoLabService.instance.resolveProxyVideoUrl(widget.item);
    final candidates = <String>[
      if (primary.isNotEmpty) primary,
      if (fallback.isNotEmpty && fallback != primary) fallback,
    ];
    for (final url in candidates) {
      if (!mounted) return;
      VideoPlayerController? ctrl;
      try {
        final isHls = url.contains('.m3u8');
        ctrl = VideoPlayerController.networkUrl(
          Uri.parse(url),
          formatHint: isHls ? VideoFormat.hls : null,
          httpHeaders: const {'User-Agent': 'Mozilla/5.0 (Linux; Android 13) Ennvo/2.19'},
        );
        await ctrl.initialize().timeout(const Duration(seconds: 12));
        if (!mounted) {
          await ctrl.dispose();
          return;
        }
        await ctrl.setLooping(true);
        await ctrl.setVolume(_videoMuted ? 0.0 : 1.0);
        await ctrl.play();
        _videoCtrl?.dispose();
        _videoCtrl = ctrl;
        setState(() {
          _videoReady = true;
          _videoFailed = false;
        });
        return;
      } catch (_) {
        await ctrl?.dispose();
      }
    }
    if (mounted) setState(() => _videoFailed = true);
  }

  void _openFullscreenPhoto() {
    if (widget.item.isVideo && _videoReady) return;
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        transitionDuration: const Duration(milliseconds: 190),
        pageBuilder: (_, __, ___) => _FullscreenPhotoViewer(
          item: widget.item,
          currentUser: widget.currentUser,
          onDownload: _download,
        ),
        transitionsBuilder: (_, anim, __, child) => FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    super.dispose();
  }

  Future<void> _loadRelated() async {
    final list = await PhotoLabService.instance.fetchRelated(widget.item, limit: 16);
    if (!mounted) return;
    setState(() {
      _related = list;
      _loadingRelated = false;
    });
  }

  Future<void> _download() async {
    if (_downloading) return;
    setState(() => _downloading = true);
    final url = PhotoLabService.instance.resolveDownloadUrl(widget.item);
    final res = await DeviceMediaSaver.saveMediaToDevice(
      source: url,
      isVideo: widget.item.isVideo,
      filenamePrefix: 'ennvo_photolab',
    );
    unawaited(PhotoLabService.instance.recordInterest(
      widget.item.title,
      category: widget.item.category,
      weight: 2.0,
    ));
    if (!mounted) return;
    setState(() => _downloading = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1600),
      ),
    );
  }

  void _openComments() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PhotoLabCommentsSheet(
        item: widget.item,
        currentUser: widget.currentUser,
      ),
    );
  }

  void _openShare() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _SharePhotoLabSheet(
        item: widget.item,
        currentUser: widget.currentUser,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : const Color(0xFFF6F8FC);
    final card = isDark ? const Color(0xFF121826) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: bg,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: card,
            border: Border(
              top: BorderSide(
                color: isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFE5EAF2),
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<int>(
                  valueListenable: PhotoLabService.instance.savedVersion,
                  builder: (_, __, ___) {
                    final saved = PhotoLabService.instance.isSaved(item.id);
                    return FilledButton.icon(
                      onPressed: () async {
                        HapticFeedback.lightImpact();
                        final nowSaved = await PhotoLabService.instance.toggleSave(
                          item,
                          userId: widget.currentUser.uid,
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(nowSaved ? 'Saved for offline viewing' : 'Removed from Saved'),
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(milliseconds: 1200),
                          ),
                        );
                      },
                      icon: EnnvoBookmarkIcon(
                        size: 19,
                        filled: saved,
                        color: saved ? EnnvoColors.goldBookmark : Colors.white,
                      ),
                      label: Text(
                        saved ? 'Saved' : 'Save',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: saved
                            ? (isDark ? Colors.white24 : const Color(0xFF0F172A))
                            : EnnvoColors.primaryBlue,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(46),
                        shape: const StadiumBorder(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _downloading ? null : _download,
                icon: _downloading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(Icons.download_rounded, size: 19, color: fg),
                label: Text(
                  'Download',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg),
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  side: BorderSide(
                    color: isDark ? Colors.white24 : const Color(0xFFD5DCE8),
                  ),
                  shape: const StadiumBorder(),
                ),
              ),
            ],
          ),
        ),
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 12, 8),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back_ios_new_rounded, color: fg, size: 20),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: _downloading ? null : _download,
                      tooltip: 'Download',
                      icon: _downloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(Icons.download_rounded, color: fg),
                    ),
                    if (item.isUserUpload &&
                        (item.authorId == widget.currentUser.uid || widget.currentUser.isCeo))
                      IconButton(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete upload?'),
                              content: const Text('This item will be permanently removed from Photo Lab.'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  style: TextButton.styleFrom(foregroundColor: EnnvoColors.danger),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (ok != true || !context.mounted) return;
                          try {
                            await PhotoLabService.instance.deleteUserPhoto(item, widget.currentUser);
                            if (context.mounted) {
                              Navigator.of(context).pop('deleted');
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Deleted from Photo Lab'), behavior: SnackBarBehavior.floating),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Could not delete: $e'), behavior: SnackBarBehavior.floating),
                              );
                            }
                          }
                        },
                        tooltip: 'Delete upload',
                        icon: const Icon(Icons.delete_outline_rounded, color: EnnvoColors.danger, size: 22),
                      ),
                    IconButton(
                      onPressed: _openShare,
                      tooltip: 'Share to Chat',
                      icon: Icon(Icons.send_rounded, color: fg, size: 21),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Main Media Card
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Container(
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: item.aspectRatio,
                      child: item.isVideo && _videoReady && _videoCtrl != null
                          ? GestureDetector(
                              onTap: () {
                                if (_videoCtrl!.value.isPlaying) {
                                  _videoCtrl!.pause();
                                } else {
                                  _videoCtrl!.play();
                                }
                                setState(() {});
                              },
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: _videoCtrl!.value.size.width,
                                      height: _videoCtrl!.value.size.height,
                                      child: VideoPlayer(_videoCtrl!),
                                    ),
                                  ),
                                  if (!_videoCtrl!.value.isPlaying)
                                    const Center(
                                      child: CircleAvatar(
                                        radius: 28,
                                        backgroundColor: Colors.black54,
                                        child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 34),
                                      ),
                                    ),
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    child: GestureDetector(
                                      onTap: () {
                                        final nextMuted = !_videoMuted;
                                        _videoCtrl?.setVolume(nextMuted ? 0.0 : 1.0);
                                        setState(() => _videoMuted = nextMuted);
                                      },
                                      child: Container(
                                        width: 34,
                                        height: 34,
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.56),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          _videoMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                                          color: Colors.white,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : GestureDetector(
                              onTap: _openFullscreenPhoto,
                              child: Stack(
                              fit: StackFit.expand,
                              children: [
                                EnnvoMediaImage(
                                  source: item.detailImageUrl,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 1080,
                                ),
                                if (!item.isVideo)
                                  Positioned(
                                    right: 12,
                                    bottom: 12,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.48),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: const Icon(
                                        Icons.fullscreen_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                    ),
                                  ),
                                if (item.isVideo && !_videoFailed)
                                  Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(alpha: 0.45),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.4,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            ),
                    ),

                    // Actions Bar (Like, Comment, Share, Save)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                      child: Row(
                        children: [
                          StreamBuilder<bool>(
                            stream: PhotoLabService.instance.watchIsLiked(item, widget.currentUser.uid),
                            builder: (_, likedSnap) {
                              final liked = likedSnap.data == true;
                              return StreamBuilder<int>(
                                stream: PhotoLabService.instance.watchLikesCount(item),
                                builder: (_, countSnap) {
                                  final count = countSnap.data ?? item.likesCount;
                                  return _DetailActionBtn(
                                    icon: EnnvoHeartIcon(
                                      size: 24,
                                      filled: liked,
                                      color: liked ? EnnvoColors.primaryBlue : fg,
                                    ),
                                    labelColor: liked ? EnnvoColors.primaryBlue : fg,
                                    label: count > 0 ? formatCompactCount(count) : 'Like',
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      PhotoLabService.instance.toggleLike(item, widget.currentUser);
                                    },
                                  );
                                },
                              );
                            },
                          ),
                          const SizedBox(width: 10),
                          _DetailActionBtn(
                            icon: EnnvoIonChatIcon(size: 27, color: fg),
                            labelColor: fg,
                            label: item.commentsCount > 0 ? formatCompactCount(item.commentsCount) : 'Comment',
                            onTap: _openComments,
                          ),
                          const SizedBox(width: 10),
                          _DetailActionBtn(
                            icon: EnnvoIonShareIcon(size: 23.5, color: fg),
                            labelColor: fg,
                            label: 'Share',
                            onTap: _openShare,
                          ),
                          const Spacer(),
                          if (!item.isVideo)
                            IconButton(
                              onPressed: _openFullscreenPhoto,
                              tooltip: 'View fullscreen',
                              icon: Icon(Icons.open_in_full_rounded, color: muted, size: 19),
                            ),
                        ],
                      ),
                    ),

                    // Creator + Title
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              EnnvoAvatar(
                                imageUrl: item.authorAvatar,
                                fallbackName: item.authorName,
                                radius: 14,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item.authorName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: fg,
                                  ),
                                ),
                              ),
                              if (item.category.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                  decoration: BoxDecoration(
                                    color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    item.category,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: EnnvoColors.primaryBlue,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            item.title,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: fg,
                              height: 1.25,
                            ),
                          ),
                          if (item.description.isNotEmpty && item.description != item.title) ...[
                            const SizedBox(height: 4),
                            Text(
                              item.description,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: muted, height: 1.35),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // More like this
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
              child: Text(
                'More like this',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: fg,
                ),
              ),
            ),
          ),
          if (_loadingRelated)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
              ),
            )
          else if (_related.isNotEmpty)
            SliverToBoxAdapter(
              child: PhotoLabMasonryGrid(
                items: _related,
                onTapItem: (next) {
                  Navigator.of(context).pushReplacement(
                    PageRouteBuilder<void>(
                      transitionDuration: const Duration(milliseconds: 160),
                      pageBuilder: (_, __, ___) => PhotoLabDetailScreen(
                        item: next,
                        currentUser: widget.currentUser,
                        onOpenProfile: widget.onOpenProfile,
                      ),
                    ),
                  );
                },
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 36)),
        ],
      ),
    );
  }
}

class _DetailActionBtn extends StatelessWidget {
  final Widget icon;
  final Color labelColor;
  final String label;
  final VoidCallback onTap;

  const _DetailActionBtn({
    required this.icon,
    required this.labelColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: labelColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoLabCommentsSheet extends StatefulWidget {
  final PhotoLabItem item;
  final EnnvoUser currentUser;

  const _PhotoLabCommentsSheet({
    required this.item,
    required this.currentUser,
  });

  @override
  State<_PhotoLabCommentsSheet> createState() => _PhotoLabCommentsSheetState();
}

class _PhotoLabCommentsSheetState extends State<_PhotoLabCommentsSheet> {
  final TextEditingController _ctrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _ctrl.clear();
    try {
      await PhotoLabService.instance.addComment(widget.item, widget.currentUser, text);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bg = isDark ? const Color(0xFF0E131E) : Colors.white;
    final fieldBg = isDark ? Colors.white.withValues(alpha: 0.09) : const Color(0xFFF1F5F9);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        height: MediaQuery.sizeOf(context).height * 0.62,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: muted.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Comments',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: fg),
                ),
              ),
              Expanded(
                child: StreamBuilder<List<PhotoLabComment>>(
                  stream: PhotoLabService.instance.watchComments(widget.item),
                  builder: (_, snap) {
                    final list = snap.data ?? const [];
                    if (list.isEmpty) {
                      return Center(
                        child: Text('Be the first to comment', style: TextStyle(color: muted)),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      itemCount: list.length,
                      itemBuilder: (_, idx) {
                        final c = list[idx];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              EnnvoAvatar(imageUrl: c.authorAvatar, fallbackName: c.authorName, radius: 16),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.authorName,
                                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(c.text, style: TextStyle(fontSize: 13.5, color: fg.withValues(alpha: 0.9))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: fieldBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: TextField(
                          controller: _ctrl,
                          style: TextStyle(color: fg, fontSize: 14),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: 'Add a comment...',
                            hintStyle: TextStyle(color: muted, fontSize: 13.5),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: _send,
                      icon: const Icon(Icons.send_rounded, color: EnnvoColors.primaryBlue),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SharePhotoLabSheet extends StatefulWidget {
  final PhotoLabItem item;
  final EnnvoUser currentUser;

  const _SharePhotoLabSheet({
    required this.item,
    required this.currentUser,
  });

  @override
  State<_SharePhotoLabSheet> createState() => _SharePhotoLabSheetState();
}

class _SharePhotoLabSheetState extends State<_SharePhotoLabSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final Set<String> _sentTo = {};
  final Set<String> _sendingTo = {};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendToConv(ChatConversation conv) async {
    if (_sendingTo.contains(conv.id) || _sentTo.contains(conv.id)) return;
    setState(() => _sendingTo.add(conv.id));
    try {
      final recipientId = conv.isGroup ? '' : conv.otherParticipantId(widget.currentUser.uid);
      await ChatService.instance.sendMessage(
        conversationId: conv.id,
        sender: widget.currentUser,
        recipientId: recipientId,
        conversation: conv,
        type: 'photolab',
        content: widget.item.title,
        mediaUrl: widget.item.detailImageUrl,
        postAuthorName: widget.item.authorName,
        postPreviewText: widget.item.title,
        photoLabId: widget.item.id,
        photoLabQuery: widget.item.category,
        photoLabVideoUrl: widget.item.videoUrl,
        photoLabIsVideo: widget.item.isVideo,
      );
      if (mounted) {
        HapticFeedback.lightImpact();
        setState(() {
          _sendingTo.remove(conv.id);
          _sentTo.add(conv.id);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _sendingTo.remove(conv.id));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final fieldBg = isDark ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9);

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.62,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0E131E) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: EnnvoMediaImage(source: widget.item.gridImageUrl, fit: BoxFit.cover, memCacheWidth: 160),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Share in Chat', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg)),
                        Text(widget.item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      SharePlus.instance.share(
                        ShareParams(text: '${widget.item.title}\n${widget.item.detailImageUrl}'),
                      );
                    },
                    icon: Icon(Icons.ios_share_rounded, color: fg, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(color: fieldBg, borderRadius: BorderRadius.circular(999)),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(fontSize: 13.5, color: fg),
                  decoration: InputDecoration(
                    hintText: 'Search friends...',
                    hintStyle: TextStyle(fontSize: 13.5, color: muted),
                    border: InputBorder.none,
                    icon: Icon(Icons.search_rounded, size: 18, color: muted),
                  ),
                ),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ChatConversation>>(
                stream: ChatService.instance.subscribeConversations(widget.currentUser.uid),
                builder: (_, snap) {
                  final q = _searchCtrl.text.trim().toLowerCase();
                  final convs = (snap.data ?? const <ChatConversation>[]).where((c) {
                    if (q.isEmpty) return true;
                    return c.displayTitle(widget.currentUser.uid).toLowerCase().contains(q);
                  }).toList();
                  if (convs.isEmpty) {
                    return Center(child: Text('No chats found', style: TextStyle(color: muted)));
                  }
                  return ListView.builder(
                    itemCount: convs.length,
                    itemBuilder: (_, idx) {
                      final c = convs[idx];
                      final sent = _sentTo.contains(c.id);
                      final sending = _sendingTo.contains(c.id);
                      return ListTile(
                        leading: EnnvoAvatar(
                          imageUrl: c.displayAvatar(widget.currentUser.uid),
                          fallbackName: c.displayTitle(widget.currentUser.uid),
                          radius: 21,
                        ),
                        title: Text(c.displayTitle(widget.currentUser.uid), style: TextStyle(color: fg, fontWeight: FontWeight.w600)),
                        trailing: FilledButton(
                          onPressed: sent ? null : () => _sendToConv(c),
                          style: FilledButton.styleFrom(
                            backgroundColor: sent ? Colors.grey.withValues(alpha: 0.25) : EnnvoColors.primaryBlue,
                            foregroundColor: sent ? muted : Colors.white,
                            shape: const StadiumBorder(),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          ),
                          child: sending
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : Text(sent ? 'Sent' : 'Send', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PhotoLabUploadScreen extends StatefulWidget {
  final EnnvoUser currentUser;

  const PhotoLabUploadScreen({super.key, required this.currentUser});

  @override
  State<PhotoLabUploadScreen> createState() => _PhotoLabUploadScreenState();
}

class _PhotoLabUploadScreenState extends State<PhotoLabUploadScreen> {
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _descCtrl = TextEditingController();
  String _category = 'Aesthetic';
  String? _mediaPath;
  bool _isVideo = false;
  bool _uploading = false;
  double _progress = 0;

  static const _categories = ['Aesthetic', 'Photography', 'Fashion', 'Nature', 'Design', 'Food', 'Travel', 'Art'];

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final p = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 88);
    if (p == null || !mounted) return;
    setState(() {
      _mediaPath = p.path;
      _isVideo = false;
    });
  }

  Future<void> _pickVideo() async {
    final v = await _picker.pickVideo(source: ImageSource.gallery);
    if (v == null || !mounted) return;
    setState(() {
      _mediaPath = v.path;
      _isVideo = true;
    });
  }

  Future<void> _publish() async {
    if (_uploading || _mediaPath == null) return;
    setState(() {
      _uploading = true;
      _progress = 0.08;
    });
    try {
      String imageUrl = '';
      String videoUrl = '';
      if (_isVideo) {
        videoUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
          filePath: _mediaPath!,
          filename: 'pl_video_${DateTime.now().millisecondsSinceEpoch}.mp4',
          pathPrefix: 'photolab/videos',
          mimeTypeHint: 'video/mp4',
          onProgress: (p) {
            if (mounted) setState(() => _progress = 0.1 + (p * 0.65));
          },
        );
        final thumbFile = File(
          '${Directory.systemTemp.path}/pl_thumb_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );
        try {
          final ok = await FcNativeVideoThumbnail().saveThumbnailToFile(
            srcFile: _mediaPath!,
            destFile: thumbFile.path,
            width: 720,
            height: 1280,
            quality: 85,
          );
          if (ok && thumbFile.existsSync()) {
            imageUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
              filePath: thumbFile.path,
              filename: 'pl_cover_${DateTime.now().millisecondsSinceEpoch}.jpg',
              pathPrefix: 'photolab/covers',
            );
          }
        } catch (_) {}
        if (imageUrl.isEmpty) imageUrl = widget.currentUser.avatar;
      } else {
        imageUrl = await EnnvoMediaUploadService.instance.uploadFilePath(
          filePath: _mediaPath!,
          filename: 'pl_photo_${DateTime.now().millisecondsSinceEpoch}.jpg',
          pathPrefix: 'photolab/photos',
          onProgress: (p) {
            if (mounted) setState(() => _progress = 0.1 + (p * 0.78));
          },
        );
      }

      if (mounted) setState(() => _progress = 0.92);
      final id = await PhotoLabService.instance.publishUserPhoto(
        author: widget.currentUser,
        title: _titleCtrl.text,
        description: _descCtrl.text,
        imageUrl: imageUrl,
        videoUrl: videoUrl,
        isVideo: _isVideo,
        category: _category,
      );
      if (mounted) Navigator.of(context).pop(id);
    } catch (e) {
      if (!mounted) return;
      setState(() => _uploading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not publish: $e'), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF070A12) : const Color(0xFFF6F8FC);
    final card = isDark ? const Color(0xFF111726) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'New Visual',
          style: TextStyle(color: fg, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
        leading: IconButton(
          icon: Icon(Icons.close_rounded, color: fg),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: (_uploading || _mediaPath == null) ? null : _publish,
              style: FilledButton.styleFrom(
                backgroundColor: EnnvoColors.primaryBlue,
                disabledBackgroundColor: isDark ? Colors.white12 : const Color(0xFFDDE3EE),
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              ),
              child: Text(
                _uploading ? '${(_progress * 100).round()}%' : 'Publish',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          if (_uploading) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _progress,
                minHeight: 5,
                backgroundColor: isDark ? Colors.white10 : const Color(0xFFE2E8F0),
                color: EnnvoColors.primaryBlue,
              ),
            ),
            const SizedBox(height: 14),
          ],
          // Hero Media Picker / Preview Card
          Container(
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(26),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: _mediaPath != null
                ? Stack(
                    children: [
                      SizedBox(
                        height: 290,
                        width: double.infinity,
                        child: _isVideo
                            ? Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 30,
                                      backgroundColor: Colors.white24,
                                      child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 36),
                                    ),
                                    SizedBox(height: 10),
                                    Text(
                                      'Video ready to publish',
                                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                                    ),
                                  ],
                                ),
                              )
                            : Image.file(File(_mediaPath!), fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 12,
                        right: 12,
                        child: GestureDetector(
                          onTap: () => setState(() {
                            _mediaPath = null;
                            _isVideo = false;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        bottom: 12,
                        child: GestureDetector(
                          onTap: _isVideo ? _pickVideo : _pickPhoto,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.swap_horiz_rounded, color: Colors.white, size: 16),
                                SizedBox(width: 5),
                                Text(
                                  'Replace',
                                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.fromLTRB(20, 32, 20, 22),
                    child: Column(
                      children: [
                        Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.auto_awesome_mosaic_outlined,
                            color: EnnvoColors.primaryBlue,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Share an aesthetic visual',
                          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: fg),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          'Upload crisp photography or short aesthetic clips to Ennvo Photo Lab.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: muted, height: 1.35),
                        ),
                        const SizedBox(height: 22),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _pickPhoto,
                                icon: const Icon(Icons.photo_library_outlined, size: 19),
                                label: const Text('Photo', style: TextStyle(fontWeight: FontWeight.w700)),
                                style: FilledButton.styleFrom(
                                  backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                                  foregroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _pickVideo,
                                icon: Icon(Icons.videocam_outlined, size: 20, color: fg),
                                label: Text('Video', style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 13),
                                  side: BorderSide(
                                    color: isDark ? Colors.white24 : const Color(0xFFDDE3EE),
                                  ),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          // Clean Details Card
          Container(
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                  child: TextField(
                    controller: _titleCtrl,
                    style: TextStyle(color: fg, fontSize: 15, fontWeight: FontWeight.w600),
                    decoration: InputDecoration(
                      labelText: 'Title',
                      hintText: 'Add a clean title...',
                      hintStyle: TextStyle(color: muted.withValues(alpha: 0.7), fontWeight: FontWeight.w400),
                      labelStyle: TextStyle(color: muted, fontSize: 13),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                Divider(height: 1, indent: 16, endIndent: 16, color: isDark ? Colors.white10 : const Color(0xFFEDF2F7)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: TextField(
                    controller: _descCtrl,
                    maxLines: 3,
                    style: TextStyle(color: fg, fontSize: 14),
                    decoration: InputDecoration(
                      labelText: 'Description',
                      hintText: 'Mood, aesthetic notes, or keywords...',
                      hintStyle: TextStyle(color: muted.withValues(alpha: 0.7)),
                      labelStyle: TextStyle(color: muted, fontSize: 13),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              'Category',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: fg),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _categories.map((cat) {
              final selected = cat == _category;
              return GestureDetector(
                onTap: () => setState(() => _category = cat),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                  decoration: BoxDecoration(
                    color: selected ? EnnvoColors.primaryBlue : card,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: selected
                          ? EnnvoColors.primaryBlue
                          : (isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
                    ),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : fg,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}


class _FullscreenPhotoViewer extends StatefulWidget {
  final PhotoLabItem item;
  final EnnvoUser currentUser;
  final Future<void> Function() onDownload;

  const _FullscreenPhotoViewer({
    required this.item,
    required this.currentUser,
    required this.onDownload,
  });

  @override
  State<_FullscreenPhotoViewer> createState() => _FullscreenPhotoViewerState();
}

class _FullscreenPhotoViewerState extends State<_FullscreenPhotoViewer> {
  final TransformationController _transformCtrl = TransformationController();
  bool _saving = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    if (_transformCtrl.value != Matrix4.identity()) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      _transformCtrl.value = Matrix4.identity()..scale(2.4);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onDoubleTap: _toggleZoom,
            child: InteractiveViewer(
              transformationController: _transformCtrl,
              minScale: 1.0,
              maxScale: 4.5,
              child: Center(
                child: EnnvoMediaImage(
                  source: item.imageUrl.isNotEmpty ? item.imageUrl : item.detailImageUrl,
                  fit: BoxFit.contain,
                  memCacheWidth: 1440,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 12, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: _saving
                            ? null
                            : () async {
                                setState(() => _saving = true);
                                await widget.onDownload();
                                if (mounted) setState(() => _saving = false);
                              },
                        icon: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: _saving
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Icon(Icons.download_rounded, color: Colors.white, size: 20),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  child: ValueListenableBuilder<int>(
                    valueListenable: PhotoLabService.instance.savedVersion,
                    builder: (_, __, ___) {
                      final saved = PhotoLabService.instance.isSaved(item.id);
                      return FilledButton.icon(
                        onPressed: () async {
                          HapticFeedback.lightImpact();
                          await PhotoLabService.instance.toggleSave(
                            item,
                            userId: widget.currentUser.uid,
                          );
                        },
                        icon: EnnvoBookmarkIcon(
                          size: 18,
                          filled: saved,
                          color: saved ? EnnvoColors.goldBookmark : Colors.white,
                        ),
                        label: Text(saved ? 'Saved' : 'Save', style: const TextStyle(fontWeight: FontWeight.w700)),
                        style: FilledButton.styleFrom(
                          backgroundColor: saved ? Colors.white24 : EnnvoColors.primaryBlue,
                          foregroundColor: Colors.white,
                          shape: const StadiumBorder(),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

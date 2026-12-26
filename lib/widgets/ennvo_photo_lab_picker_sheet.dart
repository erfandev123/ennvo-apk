import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/photo_lab_item.dart';
import '../services/photo_lab_service.dart';
import '../theme/ennvo_theme.dart';
import 'ennvo_media_image.dart';

/// Shows a sleek, fast, searchable Photo Lab picker bottom sheet.
/// Returns the selected [PhotoLabItem], or `null` if dismissed.
/// Set [mediaFilter] to `'image'` (e.g. for Song Lab covers) or `'all'` (for Banner / PFP).
Future<PhotoLabItem?> showEnnvoPhotoLabPickerSheet(
  BuildContext context, {
  String title = 'Choose from Photo Lab',
  String mediaFilter = 'all',
}) {
  return showModalBottomSheet<PhotoLabItem>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _EnnvoPhotoLabPickerSheet(
      title: title,
      mediaFilter: mediaFilter,
    ),
  );
}

class _EnnvoPhotoLabPickerSheet extends StatefulWidget {
  final String title;
  final String mediaFilter;

  const _EnnvoPhotoLabPickerSheet({
    required this.title,
    required this.mediaFilter,
  });

  @override
  State<_EnnvoPhotoLabPickerSheet> createState() => _EnnvoPhotoLabPickerSheetState();
}

class _EnnvoPhotoLabPickerSheetState extends State<_EnnvoPhotoLabPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  Timer? _debounce;

  List<PhotoLabItem> _items = const [];
  String _query = '';
  String _cursor = '';
  bool _loading = true;
  bool _loadingMore = false;

  static const List<String> _quickChips = [
    'Aesthetic',
    'Anime',
    'Wallpaper',
    'Dark',
    'Nature',
    'Neon',
    'Minimal',
    'Sunset',
  ];

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    _loadInitial();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients || _loadingMore || _loading || _cursor.isEmpty) return;
    if (_scrollCtrl.position.pixels >= _scrollCtrl.position.maxScrollExtent - 360) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadInitial() async {
    setState(() => _loading = true);
    try {
      final cached = await PhotoLabService.instance.loadCachedHome();
      final filteredCached = _applyFilter(cached);
      if (mounted && filteredCached.isNotEmpty && _query.isEmpty) {
        setState(() {
          _items = filteredCached;
          _loading = false;
        });
      }
      final res = _query.isEmpty
          ? await PhotoLabService.instance.fetchHome(
              cursor: '',
              limit: 24,
              media: widget.mediaFilter,
            )
          : await PhotoLabService.instance.search(
              query: _query,
              cursor: '',
              limit: 24,
              media: widget.mediaFilter,
            );
      if (!mounted) return;
      setState(() {
        _items = _applyFilter(res.items);
        _cursor = res.nextCursor ?? '';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _cursor.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final res = _query.isEmpty
          ? await PhotoLabService.instance.fetchHome(
              cursor: _cursor,
              limit: 24,
              media: widget.mediaFilter,
            )
          : await PhotoLabService.instance.search(
              query: _query,
              cursor: _cursor,
              limit: 24,
              media: widget.mediaFilter,
            );
      if (!mounted) return;
      final existing = _items.map((e) => e.id).toSet();
      final fresh = _applyFilter(res.items).where((e) => existing.add(e.id)).toList();
      setState(() {
        _items = [..._items, ...fresh];
        _cursor = fresh.isNotEmpty ? (res.nextCursor ?? '') : '';
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  List<PhotoLabItem> _applyFilter(List<PhotoLabItem> source) {
    return source.where((item) {
      if (item.imageUrl.trim().isEmpty) return false;
      if (widget.mediaFilter == 'image' && item.isVideo) return false;
      return true;
    }).toList();
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final q = val.trim();
      if (q == _query) return;
      _query = q;
      _cursor = '';
      unawaited(_loadInitial());
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B1120) : Colors.white;
    final fieldBg = isDark ? const Color(0xFF151E32) : const Color(0xFFF1F5F9);
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final maxH = MediaQuery.of(context).size.height * 0.84;

    return Container(
      height: maxH,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: muted.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: fg,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: muted),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) {
                _debounce?.cancel();
                _query = v.trim();
                _cursor = '';
                unawaited(_loadInitial());
              },
              style: TextStyle(color: fg, fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Search Photo Lab...',
                hintStyle: TextStyle(color: muted, fontSize: 13.5),
                prefixIcon: Icon(Icons.search_rounded, color: muted, size: 20),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.clear_rounded, color: muted, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          _query = '';
                          _cursor = '';
                          unawaited(_loadInitial());
                        },
                      )
                    : null,
                filled: true,
                fillColor: fieldBg,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _quickChips.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final label = _quickChips[idx];
                final active = _query.toLowerCase() == label.toLowerCase();
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    final next = active ? '' : label;
                    _searchCtrl.text = next;
                    _query = next;
                    _cursor = '';
                    unawaited(_loadInitial());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: active ? EnnvoColors.primaryBlue : fieldBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: active ? Colors.white : fg,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: EnnvoColors.primaryBlue,
                    ),
                  )
                : _items.isEmpty
                    ? Center(
                        child: Text(
                          'No matching items found',
                          style: TextStyle(color: muted, fontSize: 14),
                        ),
                      )
                    : GridView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.78,
                        ),
                        itemCount: _items.length + (_loadingMore ? 3 : 0),
                        itemBuilder: (_, idx) {
                          if (idx >= _items.length) {
                            return DecoratedBox(
                              decoration: BoxDecoration(
                                color: fieldBg,
                                borderRadius: BorderRadius.circular(14),
                              ),
                            );
                          }
                          final item = _items[idx];
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              Navigator.of(context).pop(item);
                            },
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  EnnvoMediaImage(
                                    source: item.imageUrl,
                                    fit: BoxFit.cover,
                                    memCacheWidth: 360,
                                  ),
                                  if (item.isVideo)
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.65),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 14,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}

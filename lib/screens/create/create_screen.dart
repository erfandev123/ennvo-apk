import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../models/ennvo_user.dart';
import '../../services/feed_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';

class CreateContentSheet extends StatefulWidget {
  final EnnvoUser currentUser;
  final String initialMode; // 'post', 'reel', 'story'

  const CreateContentSheet({
    super.key,
    required this.currentUser,
    this.initialMode = 'post',
  });

  @override
  State<CreateContentSheet> createState() => _CreateContentSheetState();
}

class _CreateContentSheetState extends State<CreateContentSheet> {
  static const List<String> _categories = ['Trending', 'Music', 'Comedy', 'Gaming', 'Tech', 'Lifestyle'];

  late String _mode;
  String _category = 'Trending';
  bool _publishing = false;
  String? _error;

  final TextEditingController _captionCtrl = TextEditingController();
  final TextEditingController _mediaUrlCtrl = TextEditingController();
  final TextEditingController _songCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
  }

  @override
  void dispose() {
    _captionCtrl.dispose();
    _mediaUrlCtrl.dispose();
    _songCtrl.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() {
      _error = null;
      _publishing = true;
    });
    try {
      final media = _mediaUrlCtrl.text.trim();
      if (_mode == 'story') {
        await FeedService.instance.createStory(
          user: widget.currentUser,
          text: _captionCtrl.text,
          mediaUrl: media,
        );
      } else {
        await FeedService.instance.createPost(
          user: widget.currentUser,
          text: _captionCtrl.text,
          type: _mode,
          mediaUrls: media.isNotEmpty ? [media] : const [],
          category: _category,
          songTitle: _songCtrl.text.trim().isNotEmpty ? _songCtrl.text.trim() : null,
        );
      }
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(_mode == 'story' ? 'Story published!' : _mode == 'reel' ? 'Reel published!' : 'Post published!'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E121B) : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      height: MediaQuery.of(context).size.height * 0.85,
      padding: EdgeInsets.only(bottom: bottomInset),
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
              color: muted.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: Icon(Icons.close_rounded, color: fg),
                ),
                Text('Create', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: fg)),
                const Spacer(),
                ElevatedButton(
                  onPressed: _publishing ? null : _publish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: EnnvoColors.primaryBlue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    shape: const StadiumBorder(),
                  ),
                  child: _publishing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Share', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Mode switcher (Post / Reel / Story)
                  Row(
                    children: [
                      _ModePill(label: 'Post', selected: _mode == 'post', onTap: () => setState(() => _mode = 'post')),
                      const SizedBox(width: 8),
                      _ModePill(label: 'Reel', selected: _mode == 'reel', onTap: () => setState(() => _mode = 'reel')),
                      const SizedBox(width: 8),
                      _ModePill(label: 'Story', selected: _mode == 'story', onTap: () => setState(() => _mode = 'story')),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Color(0xFFBE123C), fontSize: 12.5)),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EnnvoAvatar(imageUrl: widget.currentUser.avatar, fallbackName: widget.currentUser.name, radius: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _captionCtrl,
                          maxLines: 5,
                          minLines: 3,
                          style: TextStyle(fontSize: 15, color: fg),
                          decoration: InputDecoration(
                            hintText: _mode == 'story'
                                ? 'Share a quick story update...'
                                : _mode == 'reel'
                                    ? 'Describe your reel with #hashtags...'
                                    : "What's on your mind?",
                            hintStyle: TextStyle(color: muted, fontSize: 15),
                            border: InputBorder.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _mediaUrlCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 13.5, color: fg),
                    decoration: InputDecoration(
                      labelText: _mode == 'reel' ? 'Video URL (.mp4)' : 'Photo / Media URL (optional)',
                      labelStyle: TextStyle(color: muted, fontSize: 13),
                      prefixIcon: const Icon(Icons.link_rounded, color: EnnvoColors.primaryBlue, size: 19),
                      filled: true,
                      fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                      ),
                    ),
                  ),
                  if (_mediaUrlCtrl.text.trim().isNotEmpty && _mode != 'reel') ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: CachedNetworkImage(
                        imageUrl: _mediaUrlCtrl.text.trim(),
                        height: 180,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        memCacheWidth: 720,
                        errorWidget: (_, __, ___) => Container(
                          height: 90,
                          color: isDark ? Colors.white10 : const Color(0xFFF1F5F9),
                          alignment: Alignment.center,
                          child: Text('Preview ready on publish', style: TextStyle(color: muted, fontSize: 12.5)),
                        ),
                      ),
                    ),
                  ],
                  if (_mode == 'reel') ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _songCtrl,
                      style: TextStyle(fontSize: 13.5, color: fg),
                      decoration: InputDecoration(
                        labelText: 'Audio / Song Title (optional)',
                        labelStyle: TextStyle(color: muted, fontSize: 13),
                        prefixIcon: const Icon(Icons.music_note_rounded, color: EnnvoColors.primaryBlue, size: 19),
                        filled: true,
                        fillColor: isDark ? Colors.white.withValues(alpha: 0.06) : const Color(0xFFF8FAFC),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(18),
                          borderSide: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                        ),
                      ),
                    ),
                  ],
                  if (_mode != 'story') ...[
                    const SizedBox(height: 16),
                    Text('Category', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _categories.map((cat) {
                        final active = _category == cat;
                        return GestureDetector(
                          onTap: () => setState(() => _category = cat),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: active ? EnnvoColors.primaryBlue : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              cat,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: active ? Colors.white : fg,
                                fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModePill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModePill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? EnnvoColors.primaryBlue : (isDark ? Colors.white10 : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: selected ? Colors.white : (isDark ? Colors.white70 : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }
}

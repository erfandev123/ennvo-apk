import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/ennvo_user.dart';
import '../../services/feed_service.dart';
import '../../theme/ennvo_theme.dart';
import '../../widgets/ennvo_avatar.dart';
import '../../widgets/ennvo_media_image.dart';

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
  static const List<({String hex, Color start, Color end})> _bgSwatches = [
    (hex: '', start: Color(0xFFF1F5F9), end: Color(0xFFE2E8F0)),
    (hex: '#2563EB', start: Color(0xFF2563EB), end: Color(0xFF38BDF8)),
    (hex: '#7C3AED', start: Color(0xFF7C3AED), end: Color(0xFFEC4899)),
    (hex: '#0F172A', start: Color(0xFF0F172A), end: Color(0xFF1E40AF)),
    (hex: '#059669', start: Color(0xFF059669), end: Color(0xFF0EA5E9)),
    (hex: '#EA580C', start: Color(0xFFEA580C), end: Color(0xFFF43F5E)),
  ];

  final ImagePicker _picker = ImagePicker();
  late String _mode;
  String _category = 'Trending';
  String _selectedBgColor = '';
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

  Future<void> _pickGalleryPhoto() async {
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1080,
        maxHeight: 1350,
        imageQuality: 78,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !mounted) return;
      setState(() {
        _mediaUrlCtrl.text = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not pick photo from gallery.');
      }
    }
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
          bgColor: _selectedBgColor.isNotEmpty ? _selectedBgColor : '#0A84FF',
        );
      } else {
        await FeedService.instance.createPost(
          user: widget.currentUser,
          text: _captionCtrl.text,
          type: _mode,
          mediaUrls: media.isNotEmpty ? [media] : const [],
          category: _category,
          songTitle: _songCtrl.text.trim().isNotEmpty ? _songCtrl.text.trim() : null,
          bgColor: media.isEmpty && _selectedBgColor.isNotEmpty ? _selectedBgColor : null,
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
    final hasMedia = _mediaUrlCtrl.text.trim().isNotEmpty;
    final activeSwatch = _bgSwatches.firstWhere(
      (s) => s.hex == _selectedBgColor,
      orElse: () => _bgSwatches.first,
    );

    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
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
                  if (_selectedBgColor.isNotEmpty && !hasMedia && _mode != 'reel')
                    Container(
                      height: 190,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [activeSwatch.start, activeSwatch.end],
                        ),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      alignment: Alignment.center,
                      child: TextField(
                        controller: _captionCtrl,
                        textAlign: TextAlign.center,
                        maxLines: 4,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Write your highlight...',
                          hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.72), fontSize: 19),
                          border: InputBorder.none,
                        ),
                      ),
                    )
                  else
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
                  if (_mode != 'reel' && !hasMedia) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: _bgSwatches.map((sw) {
                        final selected = _selectedBgColor == sw.hex;
                        return GestureDetector(
                          onTap: () => setState(() => _selectedBgColor = sw.hex),
                          child: Container(
                            width: 30,
                            height: 30,
                            margin: const EdgeInsets.only(right: 10),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(colors: [sw.start, sw.end]),
                              border: Border.all(
                                color: selected ? EnnvoColors.primaryBlue : Colors.grey.withValues(alpha: 0.3),
                                width: selected ? 2.5 : 1,
                              ),
                            ),
                            child: sw.hex.isEmpty
                                ? const Icon(Icons.format_clear_rounded, size: 14, color: Color(0xFF475569))
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (_mode != 'reel') ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickGalleryPhoto,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: EnnvoColors.primaryBlue,
                              side: BorderSide(color: isDark ? EnnvoColors.darkDivider : EnnvoColors.lightDivider),
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                            ),
                            icon: const Icon(Icons.photo_library_outlined, size: 19),
                            label: Text(
                              hasMedia ? 'Change Gallery Photo' : 'Pick Photo from Gallery',
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
                            ),
                          ),
                        ),
                        if (hasMedia) ...[
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: () => setState(() => _mediaUrlCtrl.clear()),
                            icon: const Icon(Icons.close_rounded, color: EnnvoColors.danger),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: _mediaUrlCtrl,
                    onChanged: (_) => setState(() {}),
                    style: TextStyle(fontSize: 13.5, color: fg),
                    decoration: InputDecoration(
                      labelText: _mode == 'reel' ? 'Video URL (.mp4)' : 'Or paste Photo URL (optional)',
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
                  if (hasMedia && _mode != 'reel') ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: EnnvoMediaImage(
                        source: _mediaUrlCtrl.text.trim(),
                        height: 190,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        memCacheWidth: 720,
                        errorWidget: (_) => Container(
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

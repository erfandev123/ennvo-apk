import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/reel_post.dart';
import '../../theme/ennvo_theme.dart';

class ReelShareSheet extends StatelessWidget {
  final ReelPost reel;
  final VoidCallback onNotInterested;

  const ReelShareSheet({
    super.key,
    required this.reel,
    required this.onNotInterested,
  });

  String get _shareUrl => 'https://ennvo.vercel.app/reels/${reel.id}';

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkSurface : Colors.white;
    final fg = isDark ? Colors.white : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  'Share Reel',
                  style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: fg),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _ShareActionCircle(
                  icon: Icons.share_rounded,
                  label: 'Share via...',
                  onTap: () {
                    Navigator.of(context).pop();
                    Share.share('${reel.authorName} on Ennvo: $_shareUrl');
                  },
                ),
                _ShareActionCircle(
                  icon: Icons.link_rounded,
                  label: 'Copy link',
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: _shareUrl));
                    if (context.mounted) {
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Reel link copied'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
                _ShareActionCircle(
                  icon: Icons.visibility_off_outlined,
                  label: 'Not interested',
                  onTap: () {
                    Navigator.of(context).pop();
                    onNotInterested();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareActionCircle extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ShareActionCircle({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: EnnvoColors.primaryBlue.withValues(alpha: 0.12),
              shape: BoxShape.circle,
              border: Border.all(color: EnnvoColors.primaryBlue.withValues(alpha: 0.28)),
            ),
            child: Icon(icon, color: EnnvoColors.primaryBlue, size: 24),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              color: isDark ? Colors.white : EnnvoColors.lightTextPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../services/admin_config_service.dart';
import '../theme/ennvo_theme.dart';

/// Displays live Admin Panel notices and full-screen maintenance lock
/// synced from Firestore `appConfig/notices` and `appConfig/flags`.
class AdminNoticeOverlay extends StatelessWidget {
  const AdminNoticeOverlay({super.key});

  Color _accentFor(String type) {
    switch (type.toLowerCase()) {
      case 'warning':
        return const Color(0xFFF59E0B);
      case 'danger':
      case 'error':
      case 'urgent':
        return EnnvoColors.danger;
      case 'success':
        return EnnvoColors.success;
      default:
        return EnnvoColors.primaryBlue;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AdminAppConfig>(
      valueListenable: AdminConfigService.instance.config,
      builder: (context, cfg, _) {
        if (cfg.maintenanceMode) {
          return Material(
            color: const Color(0xFF080A0F).withValues(alpha: 0.96),
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.build_circle_outlined, color: EnnvoColors.primaryBlue, size: 64),
                      const SizedBox(height: 16),
                      const Text(
                        'Ennvo Maintenance',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        cfg.maintenanceMessage.trim().isNotEmpty
                            ? cfg.maintenanceMessage.trim()
                            : 'We are upgrading Ennvo for faster performance. Please check back shortly.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, fontSize: 14.5, height: 1.5),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return ValueListenableBuilder<Set<String>>(
          valueListenable: AdminConfigService.instance.dismissedNoticeIds,
          builder: (context, dismissed, _) {
            final pending = cfg.notices
                .where((n) => n.active && n.message.trim().isNotEmpty && !dismissed.contains(n.id))
                .toList();
            if (pending.isEmpty) return const SizedBox.shrink();

            final notice = pending.first;
            final accent = _accentFor(notice.type);
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final cardBg = isDark ? EnnvoColors.darkCard : Colors.white;
            final fg = isDark ? EnnvoColors.darkTextPrimary : EnnvoColors.lightTextPrimary;
            final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

            return Material(
              color: Colors.black54,
              child: Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 24, offset: Offset(0, 12)),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.campaign_rounded, color: accent, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              notice.title,
                              style: TextStyle(
                                color: fg,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (notice.dismissible)
                            IconButton(
                              onPressed: () => AdminConfigService.instance.dismissNotice(notice.id),
                              icon: Icon(Icons.close_rounded, color: muted),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        notice.message,
                        style: TextStyle(color: muted, fontSize: 14, height: 1.5),
                      ),
                      if (notice.dismissible) ...[
                        const SizedBox(height: 18),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () => AdminConfigService.instance.dismissNotice(notice.id),
                            child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.w600)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

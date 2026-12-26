import 'package:flutter/material.dart';
import '../../theme/ennvo_theme.dart';

class _GuidelineSection {
  final IconData icon;
  final Color color;
  final String titleEn;
  final String titleBn;
  final String bodyEn;
  final String bodyBn;

  const _GuidelineSection({
    required this.icon,
    required this.color,
    required this.titleEn,
    required this.titleBn,
    required this.bodyEn,
    required this.bodyBn,
  });
}

const List<_GuidelineSection> _kSections = <_GuidelineSection>[
  _GuidelineSection(
    icon: Icons.shield_outlined,
    color: Color(0xFF0A84FF),
    titleEn: 'Safety & Zero Harm',
    titleBn: 'নিরাপত্তা ও ক্ষতি-মুক্ত পরিবেশ',
    bodyEn:
        'Violence, self-harm encouragement, exploitation, dangerous challenges, or threats of any kind are strictly prohibited and removed immediately.',
    bodyBn:
        'হিংসা, আত্ম-ক্ষতির প্ররোচনা, শোষণ, বিপজ্জনক চ্যালেঞ্জ বা যেকোনো ধরনের হুমকি সম্পূর্ণ নিষিদ্ধ এবং তাৎক্ষণিকভাবে মুছে ফেলা হবে।',
  ),
  _GuidelineSection(
    icon: Icons.favorite_border_rounded,
    color: Color(0xFFEC4899),
    titleEn: 'Respect & Anti-Harassment',
    titleBn: 'সম্মান ও হয়রানি-বিরোধী নীতি',
    bodyEn:
        'Hate speech, bullying, doxxing, or targeted harassment toward any person or community is never allowed on Ennvo.',
    bodyBn:
        'ঘৃণামূলক বক্তব্য, বুলিং, ব্যক্তিগত তথ্য ফাঁস বা কাউকে উদ্দেশ্যপ্রণোদিতভাবে হয়রানি করা Ennvo-তে কখনোই গ্রহণযোগ্য নয়।',
  ),
  _GuidelineSection(
    icon: Icons.verified_user_outlined,
    color: Color(0xFF10B981),
    titleEn: 'Authenticity & Anti-Fake / Bot Shield',
    titleBn: 'আসল পরিচয় ও ফেক/বট প্রতিরোধ',
    bodyEn:
        'Impersonation, fake accounts, spam bots, exploit attempts, and artificial engagement manipulation result in automatic restriction or permanent ban.',
    bodyBn:
        'ভুয়া একাউন্ট, স্প্যাম বট, হ্যাক/গ্লিচ চেষ্টা এবং কৃত্রিমভাবে লাইক-ভিউ বাড়ানোর চেষ্টা করলে একাউন্ট সীমিত বা স্থায়ীভাবে ব্যান হবে।',
  ),
  _GuidelineSection(
    icon: Icons.music_note_rounded,
    color: Color(0xFF8B5CF6),
    titleEn: 'Original Content, Photos & Music',
    titleBn: 'মৌলিক কনটেন্ট, ফটো ও মিউজিক',
    bodyEn:
        'Respect creator rights when uploading reels, photos, or songs. Only share media you own or have permission to use.',
    bodyBn:
        'রিলস, ছবি বা গান আপলোড করার সময় নির্মাতার অধিকারকে সম্মান করুন। শুধু নিজের বা অনুমতিপ্রাপ্ত মিডিয়া শেয়ার করুন।',
  ),
  _GuidelineSection(
    icon: Icons.lock_outline_rounded,
    color: Color(0xFFF59E0B),
    titleEn: 'Privacy & Consent (Chat & Listen Together)',
    titleBn: 'প্রাইভেসি ও অনুমতি',
    bodyEn:
        'Never share private messages, phone numbers, or sensitive media without consent. Live Listen Together always requires mutual permission.',
    bodyBn:
        'অনুমতি ছাড়া কারও ব্যক্তিগত মেসেজ, নম্বর বা সংবেদনশীল মিডিয়া শেয়ার করবেন না। একসাথে গান শুনতে সবসময় উভয়ের অনুমতি লাগবে।',
  ),
  _GuidelineSection(
    icon: Icons.gavel_rounded,
    color: Color(0xFFE11D48),
    titleEn: 'Moderation & Appeals',
    titleBn: 'মডারেশন ও আপিল ব্যবস্থা',
    bodyEn:
        'Reported content is reviewed by the Ennvo Moderation Team. Violations follow strike warnings, temporary suspension, or permanent removal.',
    bodyBn:
        'রিপোর্ট করা কনটেন্ট Ennvo মডারেশন টিম পর্যালোচনা করে। নিয়ম ভঙ্গ হলে সতর্কতা, সাময়িক স্থগিতাদেশ বা স্থায়ীভাবে অপসারণ করা হবে।',
  ),
];

/// Powerful Facebook-style bilingual Community Guidelines screen.
class CommunityGuidelinesScreen extends StatefulWidget {
  const CommunityGuidelinesScreen({super.key});

  @override
  State<CommunityGuidelinesScreen> createState() => _CommunityGuidelinesScreenState();
}

class _CommunityGuidelinesScreenState extends State<CommunityGuidelinesScreen> {
  bool _bangla = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? EnnvoColors.darkCanvas : EnnvoColors.lightFeedBg;
    final card = isDark ? EnnvoColors.darkCard : Colors.white;
    final fg = isDark ? EnnvoColors.darkTextPrimary : EnnvoColors.lightTextPrimary;
    final muted = isDark ? EnnvoColors.darkTextMuted : EnnvoColors.lightTextMuted;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        title: Text(_bangla ? 'কমিউনিটি গাইডলাইন' : 'Community Guidelines'),
        actions: [
          TextButton(
            onPressed: () => setState(() => _bangla = !_bangla),
            child: Text(
              _bangla ? 'EN' : 'বাংলা',
              style: const TextStyle(color: EnnvoColors.primaryBlue, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0A84FF), Color(0xFF2563EB)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.verified_user_rounded, color: Colors.white, size: 32),
                const SizedBox(height: 10),
                Text(
                  _bangla
                      ? 'Ennvo নিরাপদ ও বিশ্বাসযোগ্য কমিউনিটি স্ট্যান্ডার্ড'
                      : 'Ennvo Community Standards',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _bangla
                      ? 'প্রত্যেক ইউজারের নিরাপত্তা, প্রাইভেসি ও সুন্দর অভিজ্ঞতার জন্য এই নিয়মগুলো সবার জন্য সমানভাবে প্রযোজ্য।'
                      : 'These standards keep Ennvo safe, authentic, and respectful for every creator and viewer.',
                  style: const TextStyle(color: Colors.white70, fontSize: 13.5, height: 1.45),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          for (final s in _kSections) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: s.color.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(s.icon, color: s.color, size: 22),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _bangla ? s.titleBn : s.titleEn,
                          style: TextStyle(
                            color: fg,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _bangla ? s.bodyBn : s.bodyEn,
                          style: TextStyle(color: muted, fontSize: 13.5, height: 1.45),
                        ),
                      ],
                    ),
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

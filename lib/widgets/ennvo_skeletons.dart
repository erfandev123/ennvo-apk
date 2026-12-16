import 'package:flutter/material.dart';

/// Smooth pulsing shimmer box for zero-lag skeleton loading states across Feed, Search, and Profile.
class EnnvoShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius borderRadius;

  const EnnvoShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
  });

  @override
  State<EnnvoShimmerBox> createState() => _EnnvoShimmerBoxState();
}

class _EnnvoShimmerBoxState extends State<EnnvoShimmerBox> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark ? const Color(0xFF161E2E) : const Color(0xFFE5EDF9);
    final highlight = isDark ? const Color(0xFF222E45) : const Color(0xFFF3F8FF);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(base, highlight, _ctrl.value),
            borderRadius: widget.borderRadius,
          ),
        );
      },
    );
  }
}

class EnnvoFeedSkeletonList extends StatelessWidget {
  final int count;
  const EnnvoFeedSkeletonList({super.key, this.count = 3});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        count,
        (idx) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const EnnvoShimmerBox(
                    width: 42,
                    height: 42,
                    borderRadius: BorderRadius.all(Radius.circular(999)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        EnnvoShimmerBox(
                          width: idx.isEven ? 140 : 170,
                          height: 13,
                          borderRadius: const BorderRadius.all(Radius.circular(8)),
                        ),
                        const SizedBox(height: 6),
                        const EnnvoShimmerBox(
                          width: 96,
                          height: 10,
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const EnnvoShimmerBox(
                width: double.infinity,
                height: 12,
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
              const SizedBox(height: 7),
              const EnnvoShimmerBox(
                width: 220,
                height: 12,
                borderRadius: BorderRadius.all(Radius.circular(8)),
              ),
              const SizedBox(height: 12),
              EnnvoShimmerBox(
                width: double.infinity,
                height: idx == 1 ? 185 : 240,
                borderRadius: const BorderRadius.all(Radius.circular(28)),
              ),
              const SizedBox(height: 12),
              const Row(
                children: [
                  EnnvoShimmerBox(width: 58, height: 14, borderRadius: BorderRadius.all(Radius.circular(8))),
                  SizedBox(width: 18),
                  EnnvoShimmerBox(width: 58, height: 14, borderRadius: BorderRadius.all(Radius.circular(8))),
                  SizedBox(width: 18),
                  EnnvoShimmerBox(width: 58, height: 14, borderRadius: BorderRadius.all(Radius.circular(8))),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class EnnvoSearchSkeletonList extends StatelessWidget {
  const EnnvoSearchSkeletonList({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        for (int i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                const EnnvoShimmerBox(
                  width: 44,
                  height: 44,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EnnvoShimmerBox(width: 150, height: 13),
                      SizedBox(height: 6),
                      EnnvoShimmerBox(width: 100, height: 10),
                    ],
                  ),
                ),
                const EnnvoShimmerBox(
                  width: 72,
                  height: 28,
                  borderRadius: BorderRadius.all(Radius.circular(999)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 12),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 0.72,
          ),
          itemCount: 4,
          itemBuilder: (_, __) => const EnnvoShimmerBox(
            height: 200,
            borderRadius: BorderRadius.all(Radius.circular(24)),
          ),
        ),
      ],
    );
  }
}

class EnnvoConversationSkeletonList extends StatelessWidget {
  final int count;
  const EnnvoConversationSkeletonList({super.key, this.count = 6});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 92),
      itemCount: count,
      itemBuilder: (_, idx) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const EnnvoShimmerBox(
              width: 52,
              height: 52,
              borderRadius: BorderRadius.all(Radius.circular(999)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EnnvoShimmerBox(
                    width: idx.isEven ? 145 : 175,
                    height: 13.5,
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                  const SizedBox(height: 7),
                  EnnvoShimmerBox(
                    width: idx.isEven ? 210 : 165,
                    height: 11,
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const EnnvoShimmerBox(
              width: 36,
              height: 10,
              borderRadius: BorderRadius.all(Radius.circular(8)),
            ),
          ],
        ),
      ),
    );
  }
}

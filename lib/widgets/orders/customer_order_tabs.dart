import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';

class CustomerOrderTabs extends StatelessWidget {
  const CustomerOrderTabs({
    super.key,
    required this.selected,
    required this.active,
    required this.completed,
    required this.drafts,
    required this.alerts,
    required this.onSelect,
  });

  final String selected;
  final int active;
  final int completed;
  final int drafts;
  final int alerts;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final tabs = [
      (
        id: 'active',
        title: 'Active',
        count: active,
        icon: Icons.format_list_bulleted_rounded,
      ),
      (
        id: 'completed',
        title: 'Completed',
        count: completed,
        icon: Icons.check_circle_outline_rounded,
      ),
      (
        id: 'drafts',
        title: 'Drafts',
        count: drafts,
        icon: Icons.description_outlined,
      ),
      (
        id: 'alerts',
        title: 'Alerts',
        count: alerts,
        icon: Icons.notifications_none_rounded,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final largeText = MediaQuery.textScalerOf(context).scale(13) > 19;
        final columns = largeText || constraints.maxWidth < 260
            ? 1
            : constraints.maxWidth >= 620
            ? 4
            : 2;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final tab in tabs)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: selected == tab.id,
                  child: Material(
                    color: selected == tab.id
                        ? AppColors.primary
                        : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected == tab.id
                            ? AppColors.primary
                            : const Color(0xFFE5D7E2),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => onSelect(tab.id),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              tab.icon,
                              size: 18,
                              color: selected == tab.id
                                  ? Colors.white
                                  : const Color(0xFF182447),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                tab.title,
                                style: TextStyle(
                                  color: selected == tab.id
                                      ? Colors.white
                                      : const Color(0xFF182447),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${tab.count}',
                              style: TextStyle(
                                color: selected == tab.id
                                    ? Colors.white
                                    : AppColors.primaryDark,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

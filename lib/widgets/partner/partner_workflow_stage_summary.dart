import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_text_styles.dart';

class PartnerWorkflowStage {
  const PartnerWorkflowStage({
    required this.key,
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
  });

  final String key;
  final String label;
  final int count;
  final IconData icon;
  final Color color;
}

class PartnerWorkflowStageSummary extends StatelessWidget {
  const PartnerWorkflowStageSummary({
    super.key,
    required this.title,
    required this.stages,
    required this.selectedStage,
    required this.onStageSelected,
    this.horizontal = false,
    this.compact = false,
    this.compactTileHeight = 70,
  });

  final String title;
  final List<PartnerWorkflowStage> stages;
  final String selectedStage;
  final ValueChanged<String> onStageSelected;
  final bool horizontal;
  final bool compact;
  final double compactTileHeight;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppTextStyles.titleMedium),
        SizedBox(height: compact ? 6 : 10),
        if (horizontal)
          SizedBox(
            height: compact ? 72 : 86,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: stages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => SizedBox(
                width: compact ? 142 : 150,
                child: _PartnerWorkflowStageTile(
                  stage: stages[index],
                  selected: selectedStage == stages[index].key,
                  compact: compact,
                  onTap: () => onStageSelected(stages[index].key),
                ),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 4
                  : constraints.maxWidth >= 560
                  ? 3
                  : 2;
              final gap = compact ? 6.0 : 8.0;
              final width =
                  (constraints.maxWidth - (gap * (columns - 1))) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: stages
                    .map((stage) {
                      final selected = selectedStage == stage.key;
                      return SizedBox(
                        width: width,
                        height: compact ? compactTileHeight : 86,
                        child: _PartnerWorkflowStageTile(
                          stage: stage,
                          selected: selected,
                          compact: compact,
                          onTap: () => onStageSelected(stage.key),
                        ),
                      );
                    })
                    .toList(growable: false),
              );
            },
          ),
      ],
    );
  }
}

class _PartnerWorkflowStageTile extends StatelessWidget {
  const _PartnerWorkflowStageTile({
    required this.stage,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final PartnerWorkflowStage stage;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? stage.color.withValues(alpha: 0.12) : AppColors.surface,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 12,
          vertical: compact ? 6 : 10,
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? stage.color.withValues(alpha: 0.72)
                : AppColors.divider,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(stage.icon, size: compact ? 16 : 18, color: stage.color),
                const Spacer(),
                Text(
                  '${stage.count}',
                  style: AppTextStyles.titleMedium.copyWith(
                    color: stage.color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            Text(
              stage.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style:
                  (compact
                          ? AppTextStyles.bodySmall.copyWith(
                              fontSize: 12,
                              height: 1.1,
                            )
                          : AppTextStyles.bodySmall)
                      .copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
            ),
          ],
        ),
      ),
    ),
  );
}

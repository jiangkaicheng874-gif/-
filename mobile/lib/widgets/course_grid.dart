import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/course_catalog.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// 课程库：两列卡片网格（手机窄屏自动一列）
class CourseGrid extends StatelessWidget {
  const CourseGrid({
    super.key,
    required this.entries,
    required this.onPick,
    required this.onAdd,
    this.selected,
  });

  final List<CourseEntry> entries;
  final ValueChanged<int> onPick;
  final VoidCallback onAdd;
  final int? selected;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        final columns = constraints.maxWidth >= 420 ? 2 : 1;
        final itemWidth = (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < entries.length; i++)
              SizedBox(
                width: itemWidth,
                child: CourseCard(
                  entry: entries[i],
                  selected: selected == i,
                  onTap: entries[i].available ? () => onPick(i) : null,
                ),
              ),
            SizedBox(
              width: itemWidth,
              child: Pressable(
                onTap: onAdd,
                child: Container(
                  height: 96,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.blue.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.blue.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(CupertinoIcons.add, size: 16, color: AppColors.blue),
                      const SizedBox(width: 6),
                      Text('添加课程', style: AppText.callout.copyWith(color: AppColors.blue, fontWeight: FontWeight.w600)),
                    ],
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

class CourseCard extends StatelessWidget {
  const CourseCard({super.key, required this.entry, this.selected = false, this.onTap});

  final CourseEntry entry;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = entry.available;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 96,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.blue.withValues(alpha: 0.09) : AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? AppColors.blue.withValues(alpha: 0.55) : AppColors.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  active ? CupertinoIcons.book_fill : CupertinoIcons.lock_fill,
                  size: 14,
                  color: active ? AppColors.blue : AppColors.secondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.callout.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: active ? AppColors.label : AppColors.secondary,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              active ? '${entry.subject} · ${entry.note ?? ''}' : '${entry.subject} · 未开发',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption,
            ),
          ],
        ),
      ),
    );
  }
}

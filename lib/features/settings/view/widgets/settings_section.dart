import 'package:flutter/material.dart';
import 'package:ani_dash/features/settings/view/widgets/color_picker_item.dart';
import 'package:ani_dash/features/settings/view/widgets/settings_item.dart';

enum SettingsSectionLayout { list, grid }

class SettingsSection extends StatelessWidget {
  final String title;
  final Color? titleColor;
  final VoidCallback? onTap;
  final List<Widget> children;

  // M3 Expressive Props
  final bool isExpressive;
  final double? roundness;

  // Grid layout properties
  final SettingsSectionLayout layout;
  final int gridColumns;
  final double gridCrossAxisSpacing;
  final double gridMainAxisSpacing;
  final double gridChildAspectRatio;

  const SettingsSection({
    super.key,
    required this.title,
    this.titleColor,
    this.onTap,
    required this.children,
    this.isExpressive = true,
    this.roundness,
    this.layout = SettingsSectionLayout.list,
    this.gridColumns = 2,
    this.gridCrossAxisSpacing = 8.0,
    this.gridMainAxisSpacing = 8.0,
    this.gridChildAspectRatio = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section title
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: titleColor ?? theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),

        // Children
        _buildItemsLayout(),
      ],
    );
  }

  Widget _buildItemsLayout() {
    switch (layout) {
      case SettingsSectionLayout.grid:
        return _buildGridLayout();
      case SettingsSectionLayout.list:
        return _buildListLayout();
    }
  }

  Widget _buildListLayout() {
    return Builder(
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.55),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Column(
              children:
                  children.asMap().entries.expand((entry) {
                    final index = entry.key;
                    return <Widget>[
                      _wrapChild(entry.value, false),
                      if (index < children.length - 1)
                        Divider(
                          height: 1,
                          indent: 76,
                          color: colors.outlineVariant.withValues(alpha: 0.45),
                        ),
                    ];
                  }).toList(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGridLayout() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: gridColumns,
        crossAxisSpacing: gridCrossAxisSpacing,
        mainAxisSpacing: gridMainAxisSpacing,
        childAspectRatio: gridChildAspectRatio,
      ),
      itemCount: children.length,
      itemBuilder: (context, index) {
        return _wrapChild(children[index], true);
      },
    );
  }

  Widget _wrapChild(Widget child, bool isInGrid) {
    if (child is BaseSettingsItem) {
      final commonProps = _CommonSettingsProps(
        isExpressive: isExpressive,
        roundness: roundness,
        isCompact: isInGrid,
      );

      if (child is NormalSettingsItem) {
        return NormalSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          onTap: child.onTap,
          trailingWidgets: child.trailingWidgets,
          layoutType: child.layoutType,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      } else if (child is SelectableSettingsItem) {
        return SelectableSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          onTap: child.onTap,
          trailingWidgets: child.trailingWidgets,
          layoutType: child.layoutType,
          isSelected: child.isSelected,
          isInSelectionMode: child.isInSelectionMode,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      } else if (child is ToggleableSettingsItem) {
        return ToggleableSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          trailingWidgets: child.trailingWidgets,
          layoutType: child.layoutType,
          value: child.value,
          onChanged: child.onChanged,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      } else if (child is SliderSettingsItem) {
        return SliderSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          layoutType: child.layoutType,
          value: child.value,
          onChanged: child.onChanged,
          min: child.min,
          max: child.max,
          divisions: child.divisions,
          suffix: child.suffix,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      } else if (child is DropdownSettingsItem) {
        return DropdownSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          layoutType: child.layoutType,
          value: child.value,
          items: child.items,
          onChanged: child.onChanged,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      } else if (child is SegmentedToggleSettingsItem) {
        return _buildSegmentedToggle(child, commonProps, isInGrid);
      } else if (child is ColorPickerSettingsItem) {
        return ColorPickerSettingsItem(
          key: child.key,
          icon: child.icon,
          leading: child.leading,
          iconColor: child.iconColor,
          accent: child.accent,
          title: child.title,
          description: child.description,
          layoutType: child.layoutType,
          selectedColor: child.selectedColor,
          onColorChanged: child.onColorChanged,
          colors: child.colors,
          isExpressive: commonProps.isExpressive,
          roundness: commonProps.roundness,
          isCompact: commonProps.isCompact,
          containerColor: isInGrid ? child.containerColor : Colors.transparent,
        );
      }
    }

    return child;
  }

  Widget _buildSegmentedToggle(
    SegmentedToggleSettingsItem item,
    _CommonSettingsProps props,
    bool isInGrid,
  ) {
    return SegmentedToggleSettingsItem<dynamic>(
      key: item.key,
      icon: item.icon,
      leading: item.leading,
      iconColor: item.iconColor,
      accent: item.accent,
      title: item.title,
      description: item.description,
      layoutType: item.layoutType,
      selectedValue: item.selectedValue,
      children: item.children,
      onValueChanged: item.onValueChanged,
      labels: item.labels,
      isExpressive: props.isExpressive,
      roundness: props.roundness,
      isCompact: props.isCompact,
      containerColor: isInGrid ? item.containerColor : Colors.transparent,
    );
  }
}

class _CommonSettingsProps {
  final bool isExpressive;
  final double? roundness;
  final bool isCompact;

  _CommonSettingsProps({
    required this.isExpressive,
    this.roundness,
    required this.isCompact,
  });
}

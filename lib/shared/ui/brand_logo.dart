import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ani_dash/shared/providers/settings/theme_notifier.dart';
import 'package:ani_dash/shared/localization/app_localization_controller.dart';

class BrandLogo extends ConsumerWidget {
  final double size;
  final BorderRadius? borderRadius;

  const BrandLogo({super.key, this.size = 40, this.borderRadius});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeSettingsProvider.select((s) => s.logoMode));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final useWhite =
        mode == 'dark' ||
        mode == 'white' || // Legacy: white logo on a dark background.
        (mode == 'dynamic' && isDark);
    final asset =
        useWhite
            ? 'assets/icons/anidash_logo_dark.png'
            : 'assets/icons/anidash_logo_light.png';

    final image = Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      semanticLabel: AppLocalizationController.instance.translate(
        'AniDash logo',
      ),
    );

    return borderRadius == null
        ? image
        : ClipRRect(borderRadius: borderRadius!, child: image);
  }
}

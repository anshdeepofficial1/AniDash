import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:ani_dash/core/models/universal/universal_media.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';

class CharactersTab extends StatefulWidget {
  final List<UniversalCharacter> characters;
  final bool isLoading;
  final VoidCallback? onRetry;

  const CharactersTab({
    super.key,
    required this.characters,
    this.isLoading = false,
    this.onRetry,
  });

  @override
  State<CharactersTab> createState() => _CharactersTabState();
}

class _CharactersTabState extends State<CharactersTab> {
  bool _autoRetried = false;

  @override
  void initState() {
    super.initState();
    _checkAutoRetry();
  }

  @override
  void didUpdateWidget(covariant CharactersTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkAutoRetry();
  }

  void _checkAutoRetry() {
    if (!_autoRetried &&
        widget.characters.isEmpty &&
        !widget.isLoading &&
        widget.onRetry != null) {
      _autoRetried = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.characters.isEmpty && !widget.isLoading) {
          widget.onRetry?.call();
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (widget.characters.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.people_outline,
              size: 48,
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            LocalizedText(
              'No characters found',
              style: TextStyle(
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const LocalizedText('Retry'),
              ),
            ],
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = (constraints.maxWidth / 140).floor().clamp(
          2,
          10,
        );
        return GridView.builder(
          padding: const EdgeInsets.all(10),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: 0.7,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
          itemCount: widget.characters.length,
          itemBuilder: (context, index) {
            final char = widget.characters[index];
            return _CharacterCard(character: char);
          },
        );
      },
    );
  }
}

class _CharacterCard extends StatelessWidget {
  final UniversalCharacter character;

  const _CharacterCard({required this.character});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Image
          if (character.image != null)
            CachedNetworkImage(
              imageUrl: character.image!,
              fit: BoxFit.cover,
              placeholder:
                  (context, url) =>
                      Container(color: theme.colorScheme.surfaceContainerHigh),
              errorWidget:
                  (context, url, error) => Container(
                    color: theme.colorScheme.surfaceContainerHigh,
                    child: const Icon(Icons.person),
                  ),
            )
          else
            Container(
              color: theme.colorScheme.surfaceContainerHigh,
              child: const Icon(Icons.person),
            ),

          // Gradient Overlay
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              height: 80,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.8),
                  ],
                ),
              ),
            ),
          ),

          // Text Content
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                LocalizedText(
                  character.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                if (character.role != null) ...[
                  const SizedBox(height: 2),
                  LocalizedText(
                    character.role!,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 10,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

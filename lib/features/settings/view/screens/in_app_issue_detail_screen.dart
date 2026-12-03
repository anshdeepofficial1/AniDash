import 'package:ani_dash/core/services/feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:iconsax/iconsax.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ani_dash/shared/localization/localized_text.dart';
import 'package:ani_dash/shared/localization/app_localization_controller.dart';

class InAppIssueDetailScreen extends StatefulWidget {
  const InAppIssueDetailScreen({super.key, required this.issue});

  final GitHubIssueItem issue;

  @override
  State<InAppIssueDetailScreen> createState() => _InAppIssueDetailScreenState();
}

class _InAppIssueDetailScreenState extends State<InAppIssueDetailScreen> {
  final FeedbackService _feedbackService = FeedbackService();
  final TextEditingController _replyController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  List<GitHubIssueComment> _comments = [];
  bool _loadingComments = true;
  bool _sendingReply = false;
  late String _currentState;

  @override
  void initState() {
    super.initState();
    _currentState = widget.issue.state;
    _loadComments();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadComments() async {
    setState(() => _loadingComments = true);
    final comments = await _feedbackService.fetchIssueComments(
      widget.issue.number,
    );
    if (!mounted) return;
    setState(() {
      _comments = comments;
      _loadingComments = false;
    });
  }

  Future<void> _sendReply() async {
    final text = _replyController.text.trim();
    if (text.isEmpty) return;

    final token = await _feedbackService.getGitHubToken();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      _promptForToken(onSaved: _sendReply);
      return;
    }

    setState(() => _sendingReply = true);
    final success = await _feedbackService.postIssueComment(
      widget.issue.number,
      text,
      token: token,
    );
    if (!mounted) return;
    setState(() => _sendingReply = false);

    if (success) {
      _replyController.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText('Reply posted successfully.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _loadComments();
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText(
            'Reply failed. Check the GitHub token in settings and try again.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _toggleIssueState() async {
    final token = await _feedbackService.getGitHubToken();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      _promptForToken(onSaved: _toggleIssueState);
      return;
    }

    final willClose = _currentState == 'open';
    final success = await _feedbackService.updateIssueState(
      widget.issue.number,
      close: willClose,
      token: token,
    );
    if (!mounted) return;

    if (success) {
      setState(() => _currentState = willClose ? 'closed' : 'open');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: LocalizedText(
            willClose
                ? 'Issue #${widget.issue.number} closed.'
                : 'Issue #${widget.issue.number} reopened.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText('Could not update the issue status.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _promptForToken({VoidCallback? onSaved}) {
    final tokenController = TextEditingController();
    showDialog<void>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Row(
              children: [
                Icon(Iconsax.key, size: 20),
                SizedBox(width: 8),
                LocalizedText('GitHub access token'),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LocalizedText(
                  'A GitHub personal access token with repository access is '
                  'required to reply or manage an issue.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tokenController,
                  decoration: InputDecoration(
                    labelText: AppLocalizationController.instance.translate(
                      'Personal access token',
                    ),
                    hintText: AppLocalizationController.instance.translate(
                      'ghp_xxxxxxxxxxxx',
                    ),
                    border: OutlineInputBorder(),
                  ),
                  obscureText: true,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const LocalizedText('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  final token = tokenController.text.trim();
                  if (token.isEmpty) return;
                  await _feedbackService.saveGitHubToken(token);
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext);
                  onSaved?.call();
                },
                child: const LocalizedText('Save'),
              ),
            ],
          ),
    );
  }

  Future<void> _openOnGitHub() async {
    final uri = Uri.tryParse(widget.issue.htmlUrl);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: LocalizedText('Could not open this issue on GitHub.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOpen = _currentState == 'open';
    final statusColor = isOpen ? colors.tertiary : colors.primary;
    final issueContent = _IssueContent.parse(widget.issue.body);

    return Scaffold(
      appBar: AppBar(
        title: LocalizedText('Issue #${widget.issue.number}'),
        actions: [
          IconButton(
            tooltip: isOpen ? 'Close issue' : 'Reopen issue',
            onPressed: _toggleIssueState,
            icon: Icon(
              isOpen
                  ? Icons.check_circle_outline_rounded
                  : Icons.replay_rounded,
            ),
          ),
          PopupMenuButton<_IssueAction>(
            tooltip: 'More issue actions',
            onSelected: (action) {
              switch (action) {
                case _IssueAction.token:
                  _promptForToken();
                case _IssueAction.github:
                  _openOnGitHub();
              }
            },
            itemBuilder:
                (_) => const [
                  PopupMenuItem(
                    value: _IssueAction.github,
                    child: _ActionRow(
                      icon: Icons.open_in_new_rounded,
                      label: 'Open on GitHub',
                    ),
                  ),
                  PopupMenuItem(
                    value: _IssueAction.token,
                    child: _ActionRow(
                      icon: Iconsax.key,
                      label: 'Configure token',
                    ),
                  ),
                ],
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                _CenteredContent(
                  child: _IssueHeader(
                    issue: widget.issue,
                    currentState: _currentState,
                    statusColor: statusColor,
                    metadata: issueContent.metadata,
                  ),
                ),
                const SizedBox(height: 16),
                _CenteredContent(
                  child: _DescriptionCard(markdown: issueContent.description),
                ),
                const SizedBox(height: 24),
                _CenteredContent(
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 20,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LocalizedText(
                          'Discussion',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      LocalizedText(
                        '${_comments.length} replies',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (_loadingComments)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        IconButton(
                          onPressed: _loadComments,
                          tooltip: 'Refresh replies',
                          icon: const Icon(Icons.refresh_rounded),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                if (!_loadingComments && _comments.isEmpty)
                  const _CenteredContent(child: _EmptyDiscussion())
                else
                  for (final comment in _comments) ...[
                    _CenteredContent(child: _CommentBubble(comment: comment)),
                    const SizedBox(height: 10),
                  ],
              ],
            ),
          ),
          _ReplyComposer(
            controller: _replyController,
            issueNumber: widget.issue.number,
            sending: _sendingReply,
            onSend: _sendReply,
          ),
        ],
      ),
    );
  }
}

enum _IssueAction { github, token }

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 12),
      LocalizedText(label),
    ],
  );
}

class _CenteredContent extends StatelessWidget {
  const _CenteredContent({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class _IssueHeader extends StatelessWidget {
  const _IssueHeader({
    required this.issue,
    required this.currentState,
    required this.statusColor,
    required this.metadata,
  });

  final GitHubIssueItem issue;
  final String currentState;
  final Color statusColor;
  final List<_IssueMetadata> metadata;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOpen = currentState == 'open';

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: statusColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _StatusPill(
                icon:
                    isOpen
                        ? Icons.adjust_rounded
                        : Icons.check_circle_outline_rounded,
                label: isOpen ? 'Open' : 'Resolved',
                color: statusColor,
              ),
              _NeutralPill(
                icon: Icons.schedule_rounded,
                label: DateFormat('MMM d, y • h:mm a').format(issue.createdAt),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LocalizedText(
            issue.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _UserAvatar(imageUrl: issue.authorAvatar, size: 28),
              const SizedBox(width: 9),
              Expanded(
                child: LocalizedText(
                  'Opened by @${issue.author}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (issue.labels.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children:
                  issue.labels
                      .map(
                        (label) => Chip(
                          label: LocalizedText(label),
                          visualDensity: VisualDensity.compact,
                          side: BorderSide.none,
                        ),
                      )
                      .toList(),
            ),
          ],
          if (metadata.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 16),
            _IssueMetadataGrid(items: metadata),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 5),
        LocalizedText(
          label,
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    ),
  );
}

class _NeutralPill extends StatelessWidget {
  const _NeutralPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: colors.onSurfaceVariant),
          const SizedBox(width: 5),
          LocalizedText(
            label,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _IssueMetadataGrid extends StatelessWidget {
  const _IssueMetadataGrid({required this.items});

  final List<_IssueMetadata> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 620 ? 3 : 2;
      final width = (constraints.maxWidth - ((columns - 1) * 8)) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in items)
            SizedBox(width: width, child: _MetadataTile(item: item)),
        ],
      );
    },
  );
}

class _MetadataTile extends StatelessWidget {
  const _MetadataTile({required this.item});

  final _IssueMetadata item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 62),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LocalizedText(
            item.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          LocalizedText(
            item.value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _DescriptionCard extends StatelessWidget {
  const _DescriptionCard({required this.markdown});

  final String markdown;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow.withValues(alpha: 0.82),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notes_rounded, size: 20, color: colors.primary),
              const SizedBox(width: 8),
              LocalizedText(
                'Description',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          MarkdownBody(
            data: markdown.isEmpty ? 'No description provided.' : markdown,
            selectable: true,
            styleSheet: _markdownStyle(theme),
          ),
        ],
      ),
    );
  }
}

class _CommentBubble extends StatelessWidget {
  const _CommentBubble({required this.comment});

  final GitHubIssueComment comment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _UserAvatar(imageUrl: comment.authorAvatar, size: 34),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(18),
                bottomLeft: Radius.circular(18),
                bottomRight: Radius.circular(18),
              ),
              border: Border.all(
                color: colors.outlineVariant.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    LocalizedText(
                      '@${comment.author}',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    LocalizedText(
                      DateFormat('MMM d • h:mm a').format(comment.createdAt),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                MarkdownBody(
                  data: comment.body,
                  selectable: true,
                  styleSheet: _markdownStyle(theme),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _UserAvatar extends StatelessWidget {
  const _UserAvatar({required this.imageUrl, required this.size});

  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = CircleAvatar(
      radius: size / 2,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: Icon(
        Icons.person_rounded,
        size: size * 0.55,
        color: Theme.of(context).colorScheme.onPrimaryContainer,
      ),
    );
    if (imageUrl == null || imageUrl!.isEmpty) return fallback;
    return ClipOval(
      child: Image.network(
        imageUrl!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class _EmptyDiscussion extends StatelessWidget {
  const _EmptyDiscussion();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Icon(Icons.forum_outlined, size: 34, color: colors.onSurfaceVariant),
          const SizedBox(height: 10),
          LocalizedText(
            'No replies yet',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 3),
          LocalizedText(
            'Start the discussion using the field below.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _ReplyComposer extends StatelessWidget {
  const _ReplyComposer({
    required this.controller,
    required this.issueNumber,
    required this.sending,
    required this.onSend,
  });

  final TextEditingController controller;
  final int issueNumber;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    minLines: 1,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: AppLocalizationController.instance.translate(
                        'Reply to issue #$issueNumber',
                      ),
                      hintText: AppLocalizationController.instance.translate(
                        'Write a clear response…',
                      ),
                      filled: true,
                      fillColor: colors.surfaceContainerHighest.withValues(
                        alpha: 0.6,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (sending)
                  const SizedBox.square(
                    dimension: 48,
                    child: Padding(
                      padding: EdgeInsets.all(13),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  IconButton.filled(
                    onPressed: onSend,
                    tooltip: 'Post reply',
                    icon: const Icon(Icons.send_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

MarkdownStyleSheet _markdownStyle(ThemeData theme) =>
    MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
      h1: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      h2: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      h3: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
      blockquoteDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      codeblockDecoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
    );

class _IssueMetadata {
  const _IssueMetadata(this.label, this.value);

  final String label;
  final String value;
}

class _IssueContent {
  const _IssueContent({required this.description, required this.metadata});

  final String description;
  final List<_IssueMetadata> metadata;

  static _IssueContent parse(String body) {
    if (body.trim().isEmpty) {
      return const _IssueContent(description: '', metadata: []);
    }

    final metadata = <_IssueMetadata>[];
    final descriptionLines = <String>[];
    var inDescription = false;
    final metadataPattern = RegExp(
      r'^\s*-\s*\*\*(.+?):\*\*\s*(.*)\s*$',
      caseSensitive: false,
    );

    for (final rawLine in body.split('\n')) {
      final line = rawLine.trimRight();
      final normalized = line.trim().toLowerCase();
      if (normalized == '### description' ||
          normalized == '## description' ||
          normalized == 'description') {
        inDescription = true;
        continue;
      }

      if (!inDescription) {
        final match = metadataPattern.firstMatch(line);
        if (match != null) {
          final label = match.group(1)?.trim() ?? '';
          final value = match.group(2)?.trim() ?? '';
          if (label.isNotEmpty && value.isNotEmpty) {
            metadata.add(_IssueMetadata(label, value));
          }
          continue;
        }
        if (normalized.startsWith('###') ||
            normalized == '---' ||
            normalized.isEmpty) {
          continue;
        }
      }

      if (inDescription) descriptionLines.add(line);
    }

    final description = descriptionLines.join('\n').trim();
    return _IssueContent(
      description: description.isEmpty ? body.trim() : description,
      metadata: metadata,
    );
  }
}

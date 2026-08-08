import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/comment.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import 'comment_avatar.dart';
import 'comments_sheet.dart';

/// Compact Comments preview embedded directly on the Story Details page —
/// a couple of the most recent comments plus a quick composer, with "Show
/// all comments" handing off to the fully paginated comments_sheet.dart for
/// everything beyond that. Deliberately its own small, independent fetch
/// (not blocking or sharing state with the rest of the details page) so a
/// slow/failed comments load can never hold up or break the page around it
/// — the whole point of "must not cause any lag on the Story Details page."
class StoryCommentsSection extends StatefulWidget {
  final String storyId;
  const StoryCommentsSection({super.key, required this.storyId});

  @override
  State<StoryCommentsSection> createState() => _StoryCommentsSectionState();
}

class _StoryCommentsSectionState extends State<StoryCommentsSection> {
  final TextEditingController _inputController = TextEditingController();
  List<StoryComment> _preview = [];
  int _total = 0;
  bool _loading = true;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final page = await ApiService.getComments(widget.storyId, limit: 2);
      if (!mounted) return;
      setState(() {
        _preview = page.comments;
        _total = page.total ?? page.comments.length;
        _loading = false;
      });
    } catch (e) {
      // Silent — a failed comments preview shouldn't put an error banner on
      // an otherwise-fine Story Details page. It just quietly shows nothing.
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final text = _inputController.text.trim();
    if (text.isEmpty || _sending) return;

    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = await authProvider.getValidAccessToken();
    if (!mounted) return;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please log in to comment.')));
      return;
    }

    setState(() => _sending = true);
    try {
      final comment = await ApiService.postComment(token, widget.storyId, text);
      if (!mounted) return;
      setState(() {
        _preview = [comment, ..._preview].take(2).toList();
        _total += 1;
        _sending = false;
      });
      _inputController.clear();
      FocusScope.of(context).unfocus();
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not post comment. Please try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(width: 3, height: 16, decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 8),
            Text('Comments ($_total)', style: const TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 12),

        for (final comment in _preview) ...[
          _PreviewRow(comment: comment),
          const SizedBox(height: 12),
        ],

        if (_total > _preview.length)
          GestureDetector(
            onTap: () => showCommentsSheet(context, storyId: widget.storyId, initialTotal: _total),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Text('Show all comments', style: TextStyle(color: AppTheme.primary.withOpacity(0.9), fontSize: 12.5, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, color: AppTheme.primary.withOpacity(0.9), size: 16),
                ],
              ),
            ),
          ),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  style: const TextStyle(color: AppTheme.textHigh, fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: "What's your thoughts?",
                    hintStyle: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 12),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
              ),
              _sending
                  ? const Padding(
                      padding: EdgeInsets.all(8),
                      child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2)),
                    )
                  : IconButton(
                      icon: const Icon(Icons.send_rounded, color: AppTheme.primary, size: 20),
                      onPressed: _submit,
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PreviewRow extends StatelessWidget {
  final StoryComment comment;
  const _PreviewRow({required this.comment});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CommentAvatar(avatarIndex: comment.avatarIndex, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      comment.displayName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppTheme.textHigh, fontSize: 12.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(comment.relativeTime, style: const TextStyle(color: AppTheme.textFaint, fontSize: 10.5)),
                ],
              ),
              const SizedBox(height: 2),
              Text(comment.text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5, height: 1.4)),
            ],
          ),
        ),
      ],
    );
  }
}

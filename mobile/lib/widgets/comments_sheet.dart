import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/comment.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import 'comment_avatar.dart';

/// Full paginated Comments list, opened as a tall draggable bottom sheet
/// from Story Details' "Show all comments" — same comment row styling as
/// the inline preview (see StoryCommentsSection) so switching between the
/// two never feels like a different feature, just more of the same one.
Future<void> showCommentsSheet(BuildContext context, {required String storyId, required int initialTotal}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _CommentsSheet(storyId: storyId, initialTotal: initialTotal),
  );
}

class _CommentsSheet extends StatefulWidget {
  final String storyId;
  final int initialTotal;
  const _CommentsSheet({required this.storyId, required this.initialTotal});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _inputController = TextEditingController();
  final List<StoryComment> _comments = [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _sending = false;
  int _total = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _total = widget.initialTotal;
    _loadFirstPage();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _inputController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loadingMore || !_hasMore) return;
    if (_scrollController.position.pixels > _scrollController.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<void> _loadFirstPage() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ApiService.getComments(widget.storyId, limit: 20);
      if (!mounted) return;
      setState(() {
        _comments
          ..clear()
          ..addAll(page.comments);
        _hasMore = page.hasMore;
        _total = page.total ?? _total;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load comments — pull to retry.';
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_comments.isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final page = await ApiService.getComments(widget.storyId, beforeId: _comments.last.id, limit: 20);
      if (!mounted) return;
      setState(() {
        _comments.addAll(page.comments);
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loadingMore = false);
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
        _comments.insert(0, comment);
        _total += 1;
        _sending = false;
      });
      _inputController.clear();
      // New comment is now the very first item — a quick scroll-to-top so
      // the person who just posted actually sees it land, instead of it
      // silently appearing above whatever they were scrolled down to.
      if (_scrollController.hasClients) {
        _scrollController.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not post comment. Please try again.')));
      }
    }
  }

  Future<void> _like(int index) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = await authProvider.getValidAccessToken();
    if (!mounted) return;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please log in to like comments.')));
      return;
    }
    // Optimistic — the whole point of a like tap is that it feels instant.
    setState(() => _comments[index] = _comments[index].copyWith(likeCount: _comments[index].likeCount + 1));
    try {
      await ApiService.likeComment(token, _comments[index].id);
    } catch (_) {
      if (mounted) {
        setState(() => _comments[index] = _comments[index].copyWith(likeCount: _comments[index].likeCount - 1));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, sheetScrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppTheme.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(2))),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Comments ($_total)', style: const TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w800)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white10),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                    : _error != null
                        ? Center(child: Text(_error!, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13)))
                        : _comments.isEmpty
                            ? const Center(
                                child: Text('No comments yet — be the first to say something.', style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                              )
                            : ListView.builder(
                                controller: _scrollController,
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                itemCount: _comments.length + (_hasMore ? 1 : 0),
                                itemBuilder: (context, index) {
                                  if (index >= _comments.length) {
                                    return const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 16),
                                      child: Center(child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2)),
                                    );
                                  }
                                  return _CommentRow(comment: _comments[index], onLike: () => _like(index));
                                },
                              ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          decoration: BoxDecoration(
                            color: AppTheme.surface,
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(color: Colors.white.withOpacity(0.08)),
                          ),
                          child: TextField(
                            controller: _inputController,
                            style: const TextStyle(color: AppTheme.textHigh, fontSize: 13.5),
                            maxLines: 4,
                            minLines: 1,
                            decoration: const InputDecoration(
                              hintText: "What's your thoughts?",
                              hintStyle: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(vertical: 12),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _sending
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2)),
                            )
                          : IconButton(
                              icon: const Icon(Icons.send_rounded, color: AppTheme.primary),
                              onPressed: _submit,
                            ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CommentRow extends StatelessWidget {
  final StoryComment comment;
  final VoidCallback onLike;
  const _CommentRow({required this.comment, required this.onLike});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Not wrapped in any tap handler — no profile to navigate to.
          CommentAvatar(avatarIndex: comment.avatarIndex, size: 34),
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
                        style: const TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (comment.isAdminCreated) ...[
                      const SizedBox(width: 5),
                      const Icon(Icons.verified_rounded, color: AppTheme.primary, size: 13),
                    ],
                    const SizedBox(width: 6),
                    Text(comment.relativeTime, style: const TextStyle(color: AppTheme.textFaint, fontSize: 11)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(comment.text, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: onLike,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                children: [
                  const Icon(Icons.favorite_border_rounded, color: AppTheme.textMuted, size: 17),
                  if (comment.likeCount > 0) ...[
                    const SizedBox(height: 2),
                    Text('${comment.likeCount}', style: const TextStyle(color: AppTheme.textFaint, fontSize: 10.5)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

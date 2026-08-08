import 'package:flutter/material.dart';
import '../models/message.dart';
import '../theme/app_theme.dart';

class ChatBubble extends StatelessWidget {
  final Message message;
  final bool isChallenge;

  const ChatBubble({super.key, required this.message, this.isChallenge = false});

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.82,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: isUser ? AppTheme.userBubble : AppTheme.aiBubble,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(18),
                topRight: const Radius.circular(18),
                bottomLeft: Radius.circular(isUser ? 18 : 4),
                bottomRight: Radius.circular(isUser ? 4 : 18),
              ),
              border: Border.all(
                color: isUser ? AppTheme.primary.withOpacity(0.3) : Colors.white.withOpacity(0.06),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildParsedMessageText(context, message.content, isUser),
                const SizedBox(height: 4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (isChallenge && isUser && message.scoreDelta != null && message.scoreDelta != 0) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: message.scoreDelta! < 0 ? AppTheme.danger.withOpacity(0.9) : AppTheme.success.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${message.scoreDelta! > 0 ? '+' : ''}${message.scoreDelta} Point',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                    Text(
                      _formatTime(message.createdAt),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                      ),
                    ),
                    if (isUser) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.done_all, color: AppTheme.primary, size: 14),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParsedMessageText(BuildContext context, String content, bool isUser) {
    if (isUser) {
      return Text(
        content,
        style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, height: 1.4),
      );
    }

    final italicRegex = RegExp(r'\*(.*?)\*');
    final matches = italicRegex.allMatches(content);

    if (matches.isEmpty) {
      return Text(
        content,
        style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, height: 1.4),
      );
    }

    List<InlineSpan> spans = [];
    int currentIndex = 0;

    for (final match in matches) {
      if (match.start > currentIndex) {
        spans.add(
          TextSpan(
            text: content.substring(currentIndex, match.start),
            style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, height: 1.4),
          ),
        );
      }

      final italicText = match.group(1) ?? '';
      spans.add(
        TextSpan(
          text: italicText,
          style: const TextStyle(
            color: AppTheme.narrationText,
            fontStyle: FontStyle.italic,
            fontSize: 14.5,
            height: 1.4,
          ),
        ),
      );

      currentIndex = match.end;
    }

    if (currentIndex < content.length) {
      spans.add(
        TextSpan(
          text: content.substring(currentIndex),
          style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, height: 1.4),
        ),
      );
    }

    return RichText(
      text: TextSpan(children: spans),
    );
  }

  String _formatTime(DateTime date) {
    final hour = date.hour > 12 ? date.hour - 12 : (date.hour == 0 ? 12 : date.hour);
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'pm' : 'am';
    return '$hour:$minute $period';
  }
}

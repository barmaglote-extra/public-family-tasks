import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:tasks/main.dart';
import 'package:tasks/models/task_comment.dart';
import 'package:tasks/services/comments_service.dart';
import 'package:tasks/services/update_provider.dart';
import 'package:tasks/widgets/localized_text.dart';

/// Comment feed of a task (or of a subtask when [subtaskId] is set) with an
/// input to add a new comment without entering the task edit mode.
class CommentsSection extends StatefulWidget {
  final int taskId;
  final int? subtaskId;

  const CommentsSection({super.key, required this.taskId, this.subtaskId});

  @override
  State<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends State<CommentsSection> {
  final _commentsService = locator<CommentsService>();
  final _updateProvider = locator<UpdateProvider>();
  final _controller = TextEditingController();
  List<TaskComment> _comments = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
    _updateProvider.addListener(_load);
  }

  @override
  void didUpdateWidget(covariant CommentsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId || oldWidget.subtaskId != widget.subtaskId) _load();
  }

  @override
  void dispose() {
    _updateProvider.removeListener(_load);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final comments = widget.subtaskId != null
        ? await _commentsService.getSubtaskComments(widget.subtaskId!)
        : await _commentsService.getTaskComments(widget.taskId);
    if (!mounted) return;
    setState(() => _comments = comments);
  }

  Future<void> _add() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _saving) return;
    setState(() => _saving = true);
    await _commentsService.addComment(taskId: widget.taskId, subtaskId: widget.subtaskId, text: text);
    _controller.clear();
    await _load();
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _edit(TaskComment comment) async {
    final text = await _showCommentEditor(context, initialText: comment.text, title: context.tr('comments.edit'));
    if (text == null || text.trim().isEmpty || text.trim() == comment.text) return;
    await _commentsService.updateComment(comment.id, text);
    await _load();
  }

  Future<void> _delete(TaskComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('comments.delete_confirm')),
        content: Text(comment.text, maxLines: 4, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(context.tr('comments.cancel'))),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: Text(context.tr('comments.delete'))),
        ],
      ),
    );
    if (confirmed != true) return;
    await _commentsService.deleteComment(comment.id);
    await _load();
  }

  void _showActions(TaskComment comment) {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit),
              title: Text(context.tr('comments.edit')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _edit(comment);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: Text(context.tr('comments.delete')),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _delete(comment);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('dd.MM.yyyy HH:mm');

    return Card(
      color: Colors.white,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.forum_outlined, size: 24, color: Colors.teal),
                const SizedBox(width: 8),
                Text(
                  context.tr('comments.title'),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
                if (_comments.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text('(${_comments.length})', style: TextStyle(fontSize: 16, color: Colors.grey.shade600)),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 5,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      hintText: context.tr('comments.add_hint'),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.send, color: Colors.teal),
                  tooltip: context.tr('comments.add'),
                  onPressed: _saving ? null : _add,
                ),
              ],
            ),
            if (_comments.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12.0),
                child: Text(context.tr('comments.empty'), style: TextStyle(color: Colors.grey.shade600)),
              )
            else
              ..._comments.map(
                (comment) => InkWell(
                  onLongPress: () => _showActions(comment),
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: Colors.teal.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.teal.withValues(alpha: 0.2)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(comment.text, style: const TextStyle(fontSize: 14)),
                              const SizedBox(height: 4),
                              Text(
                                comment.updatedAt != null
                                    ? '${dateFormat.format(comment.createdAt)} · ${context.tr('comments.edited')}'
                                    : dateFormat.format(comment.createdAt),
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.more_vert, size: 18),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _showActions(comment),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Dialog with a multi-line text field; returns the entered text or null.
Future<String?> _showCommentEditor(BuildContext context, {String initialText = '', required String title}) {
  final controller = TextEditingController(text: initialText);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        minLines: 3,
        maxLines: 8,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          hintText: context.tr('comments.add_hint'),
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.tr('comments.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(controller.text),
          child: Text(context.tr('comments.save')),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}

/// Quick "add comment" from task lists (long press on a task row): asks for
/// the text and stores it without opening the task.
Future<void> showAddCommentDialog(BuildContext context, {required int taskId, int? subtaskId, String? taskName}) async {
  final text = await _showCommentEditor(
    context,
    title: taskName == null ? context.tr('comments.add_comment') : '${context.tr('comments.add_comment')}: $taskName',
  );
  if (text == null || text.trim().isEmpty) return;
  await locator<CommentsService>().addComment(taskId: taskId, subtaskId: subtaskId, text: text);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('comments.added')), duration: const Duration(seconds: 2)),
    );
  }
}

/// Small "💬 N" marker for task rows; hidden when the task has no comments.
class CommentCountBadge extends StatefulWidget {
  final int? taskId;
  final int? subtaskId;

  const CommentCountBadge({super.key, this.taskId, this.subtaskId});

  @override
  State<CommentCountBadge> createState() => _CommentCountBadgeState();
}

class _CommentCountBadgeState extends State<CommentCountBadge> {
  final _commentsService = locator<CommentsService>();
  final _updateProvider = locator<UpdateProvider>();
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _updateProvider.addListener(_load);
  }

  @override
  void didUpdateWidget(covariant CommentCountBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.taskId != widget.taskId || oldWidget.subtaskId != widget.subtaskId) _load();
  }

  @override
  void dispose() {
    _updateProvider.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final count = widget.subtaskId != null
        ? await _commentsService.countForSubtask(widget.subtaskId!)
        : widget.taskId != null
            ? await _commentsService.countForTask(widget.taskId!)
            : 0;
    if (!mounted || count == _count) return;
    setState(() => _count = count);
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4.0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.chat_bubble_outline, size: 14, color: Colors.teal.shade400),
          const SizedBox(width: 2),
          Text('$_count', style: TextStyle(fontSize: 12, color: Colors.teal.shade600)),
        ],
      ),
    );
  }
}

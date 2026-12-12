/// A single comment of a task (subtaskId == null) or of a subtask.
/// Stored in the `task_comments` table.
class TaskComment {
  final int id;
  final int taskId;
  final int? subtaskId;
  final String text;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const TaskComment({
    required this.id,
    required this.taskId,
    required this.subtaskId,
    required this.text,
    required this.createdAt,
    this.updatedAt,
  });

  factory TaskComment.fromMap(Map<String, dynamic> map) {
    return TaskComment(
      id: map['id'] as int,
      taskId: map['task_id'] as int,
      subtaskId: map['subtask_id'] as int?,
      text: (map['text'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: map['updated_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}

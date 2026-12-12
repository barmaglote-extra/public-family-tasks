import 'package:tasks/models/todo_recurrent.dart';
import 'package:tasks/main.dart';
import 'package:tasks/services/task_completions_service.dart';
import 'package:tasks/services/tasks_service.dart';
import 'package:tasks/utils/date_utils.dart';

class RecurringTasksService {
  static const List<String> intervals = ['daily', 'weekly', 'monthly', 'yearly'];

  final _tasksService = locator<TasksService>();
  final _taskCompletionsService = locator<TaskCompletionsService>();

  Future<List<TodoRecurrent>?> getRecurringTasks(String recurrenceType, {int? collectionId}) async {
    return await _tasksService.getItemsByField<TodoRecurrent>({
      'recurrenceInterval': recurrenceType,
      if (collectionId != null) 'collectionId': collectionId,
    });
  }

  Future<List<TodoRecurrent>> getTodayRecurringTasks({int? collectionId}) async {
    final allTasks = await _tasksService.getTodayRecurrentTasks();
    if (collectionId == null) return allTasks;
    return allTasks.where((task) => task.collectionId == collectionId).toList();
  }

  /// Ids of tasks completed in the current period of [interval].
  Future<Set<int>> _completedInCurrentPeriod(String interval) {
    final period = currentPeriod(interval);
    return _taskCompletionsService.getCompletedTaskIds(period.start, period.end);
  }

  /// For every task: is it done in the current period of its own interval
  /// (today / this ISO week / this month / this year)?
  Future<Map<int, bool>> getTodayCompletionStatuses(List<TodoRecurrent> tasks) async {
    final completedByInterval = <String, Set<int>>{};
    final completionStatus = <int, bool>{};

    for (final task in tasks) {
      final interval = _normalize(task.recurrenceInterval);
      final completed = completedByInterval[interval] ??= await _completedInCurrentPeriod(interval);
      completionStatus[task.id] = completed.contains(task.id);
    }

    return completionStatus;
  }

  Future<Map<String, int>> getTodayRecurringTasksStats({int? collectionId}) async {
    final tasks = await getTodayRecurringTasks(collectionId: collectionId);
    final completionStatus = await getTodayCompletionStatuses(tasks);

    return {
      'total': tasks.length,
      'completed': completionStatus.values.where((status) => status).length,
    };
  }

  /// Per interval: how many recurring tasks exist and how many of them are
  /// already done in the current period (e.g. monthly: 2 of 5 this month).
  Future<Map<String, ({int total, int completed})>> getCurrentPeriodStatsByInterval() async {
    final tasks = await getTodayRecurringTasks();
    final statuses = await getTodayCompletionStatuses(tasks);

    final result = {for (final i in intervals) i: (total: 0, completed: 0)};
    for (final task in tasks) {
      final interval = _normalize(task.recurrenceInterval);
      final current = result[interval] ?? (total: 0, completed: 0);
      result[interval] = (
        total: current.total + 1,
        completed: current.completed + ((statuses[task.id] ?? false) ? 1 : 0),
      );
    }
    return result;
  }

  static String _normalize(String? interval) {
    final value = interval?.toLowerCase();
    return intervals.contains(value) ? value! : 'daily';
  }
}

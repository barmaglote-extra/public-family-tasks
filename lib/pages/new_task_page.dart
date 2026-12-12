import 'package:flutter/material.dart';
import 'package:tasks/app_drawer.dart';
import 'package:tasks/main.dart';
import 'package:tasks/models/subtodo_data.dart';
import 'package:tasks/models/todo_collection.dart';
import 'package:tasks/models/todo_data.dart';
import 'package:tasks/services/collections_service.dart';
import 'package:tasks/services/comments_service.dart';
import 'package:tasks/services/sub_tasks_service.dart';
import 'package:tasks/services/tasks_service.dart';
import 'package:tasks/services/templates_service.dart';
import 'package:tasks/services/update_provider.dart';
import 'package:tasks/widgets/date_picker_field.dart';
import 'package:tasks/widgets/repeat_period_dropdown.dart';
import 'package:tasks/widgets/task_description_field.dart';
import 'package:tasks/widgets/task_name_field.dart';
import 'package:tasks/widgets/task_type_dropdown.dart';
import 'package:tasks/widgets/urgency_dropdown.dart';
import 'package:tasks/services/ai_service.dart';
import 'package:tasks/services/ai_settings_service.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:provider/provider.dart';
import 'package:tasks/services/localization_service.dart';
import 'package:tasks/services/speech_settings.dart';
import 'package:tasks/widgets/localized_text.dart';

import '../widgets/collection_dropdown.dart';

class NewTaskPage extends StatefulWidget {
  final int? collectionId;
  final Map<String, dynamic>? importedTaskData; // Added for import functionality
  final int? templateId; // Add this field for template support
  final _tasksService = locator<TasksService>();
  final _collectionsService = locator<CollectionsService>();
  final _subTasksService = locator<SubTasksService>();
  final _templatesService = locator<TemplatesService>(); // Add this service
  final _updateProvider = locator<UpdateProvider>();

  NewTaskPage({
    super.key,
    required this.title,
    this.collectionId,
    this.importedTaskData, // Added import parameter
    this.templateId, // Add template parameter
  });

  final String title;

  @override
  State<NewTaskPage> createState() => _NewTasksPageState();
}

class _NewTasksPageState extends State<NewTaskPage> {
  final TextEditingController _textController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _dueDateController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  ToDoCollection? collection;
  List<ToDoCollection> allCollections = [];
  ToDoCollection? selectedCollection;

  String taskType = 'regular';
  String? repeatPeriod;
  int? urgency = 0;

  List<Map<String, dynamic>> subTasks = [];
  bool _isImportedTask = false; // Flag to track if this is imported
  List<String> _importedComments = []; // Comments of an imported (shared) task

  // AI
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  String _heardText = '';
  bool _aiBusy = false;

  void _addTask() async {
    if (taskType == 'recurrent' && (repeatPeriod == null || repeatPeriod == '')) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Frequency is missing"),
          duration: const Duration(seconds: 2),
          backgroundColor: Colors.red[300],
        ),
      );
      return;
    }

    if (_textController.text == '') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Title is missing"),
          duration: const Duration(seconds: 2),
          backgroundColor: Colors.red[300],
        ),
      );
      return;
    }

    if ((widget.collectionId == null || widget.collectionId == -1) && selectedCollection == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("Please select a collection"),
          duration: const Duration(seconds: 2),
          backgroundColor: Colors.red[300],
        ),
      );
      return;
    }

    final todoData = TodoData(
      name: _textController.text,
      collectionId:
          (widget.collectionId != null && widget.collectionId != -1) ? widget.collectionId! : selectedCollection!.id,
      taskType: taskType,
      recurrenceRule: repeatPeriod ?? '',
      isCompleted: 0,
      description: _descriptionController.text,
      comments: '',
      urgency: urgency ?? 0,
      dueDate: DateTime.tryParse(_dueDateController.value.text)?.millisecondsSinceEpoch,
    );

    // Use the id returned by the insert (looking the task up by name used to
    // attach subtasks to an older task with the same name).
    final taskId = await widget._tasksService.addItem(todoData);
    final commentsService = locator<CommentsService>();

    for (final text in _importedComments) {
      await commentsService.addComment(taskId: taskId, text: text);
    }

    for (int i = 0; i < subTasks.length; i++) {
      final subTask = subTasks[i];
      final subTaskData = SubTodoData(
        name: subTask['name']!.text,
        taskId: taskId,
        isCompleted: 0,
        dueDate: DateTime.tryParse(subTask['dueDate']!.text)?.millisecondsSinceEpoch,
        description: '',
        comments: '',
        urgency: null,
        orderIndex: i,
      );
      final subTaskId = await widget._subTasksService.addItem(subTaskData);
      for (final text in (subTask['comments'] as List<String>? ?? const <String>[])) {
        await commentsService.addComment(taskId: taskId, subtaskId: subTaskId, text: text);
      }
    }

    if (mounted) {
      Navigator.pop(context, true);
      widget._updateProvider.notifyListeners();
    }
  }

  void _addSubTask() {
    setState(() {
      subTasks.add({
        'uid': UniqueKey().toString(),
        'name': TextEditingController(),
        'dueDate': TextEditingController(),
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _removeSubTask(int index) {
    setState(() {
      (subTasks[index]['name'] as TextEditingController?)?.dispose();
      (subTasks[index]['dueDate'] as TextEditingController?)?.dispose();
      subTasks.removeAt(index);
    });
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex -= 1;
      final item = subTasks.removeAt(oldIndex);
      subTasks.insert(newIndex, item);
    });
  }

  Future<String?> _speechLocaleId() async {
    final appLocale = Provider.of<LocalizationService>(context, listen: false).currentLocale;
    final choice = await SpeechSettings.load();

    if (choice == 'system') {
      return (await _speech.systemLocale())?.localeId;
    }

    final lang = choice == 'app' ? appLocale.languageCode.toLowerCase() : choice;
    final country = choice == 'app' ? (appLocale.countryCode ?? '').toLowerCase() : '';

    final locales = await _speech.locales();
    String norm(String s) => s.toLowerCase().replaceAll('-', '_');

    // 1) exact match (ru_ru), 2) any locale of the same language (ru_*)
    if (country.isNotEmpty) {
      for (final l in locales) {
        if (norm(l.localeId) == '${lang}_$country') return l.localeId;
      }
    }
    for (final l in locales) {
      if (norm(l.localeId).startsWith('${lang}_')) return l.localeId;
    }
    return null;
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }

    final available = await _speech.initialize(
      onError: (e) {
        if (!mounted) return;
        setState(() => _isListening = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Speech error: ${e.errorMsg}'), backgroundColor: Colors.red),
        );
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
    );

    if (!available) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Speech recognition is not available')),
      );
      return;
    }

    setState(() {
      _isListening = true;
      _heardText = '';
    });

    final localeId = await _speechLocaleId();
    if (localeId == null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This language is not available for speech recognition on the device')),
      );
    }

    await _speech.listen(
      localeId: localeId,
      onResult: (result) {
        if (!mounted) return;
        setState(() {
          _heardText = result.recognizedWords;
          _descriptionController.text = result.recognizedWords;
        });
      },
    );
  }

  Future<void> _aiFillTask() async {
    if (!await AiSettingsService().isConfigured()) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configure AI in Settings first')),
      );
      return;
    }
    if (!mounted) return;

    final inputController = TextEditingController(text: _heardText);
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Describe the task'),
        content: TextField(
          controller: inputController,
          autofocus: true,
          minLines: 2,
          maxLines: 6,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, inputController.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (note == null || note.trim().isEmpty) return;

    setState(() => _aiBusy = true);
    try {
      final result = await AiService().parseTask(note.trim());
      if (!mounted) return;

      setState(() {
        _textController.text = result['title'] as String;
        _descriptionController.text = result['description'] as String;

        // The AI result is a regular task, so reset the type and replace subtasks
        taskType = 'regular';
        repeatPeriod = null;
        for (var st in subTasks) {
          (st['name'] as TextEditingController?)?.dispose();
          (st['dueDate'] as TextEditingController?)?.dispose();
        }
        subTasks = (result['subtasks'] as List<String>).map((name) {
          return {
            'uid': UniqueKey().toString(),
            'name': TextEditingController(text: name),
            'dueDate': TextEditingController(),
          };
        }).toList();
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('AI error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _aiBusy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _loadData().then((_) {
      _loadImportedData(); // Load imported data after collections are loaded
      _loadTemplateData(); // Load template data after collections are loaded
    });
  }

  Future<void> _loadData() async {
    if (widget.collectionId != null && widget.collectionId != -1) {
      final data = await widget._collectionsService.getItemById(widget.collectionId!);
      setState(() {
        collection = data;
      });
    } else {
      final data = await widget._collectionsService.getItems();
      setState(() {
        allCollections = data;
      });
    }
  }

  Future<void> _loadImportedData() async {
    if (widget.importedTaskData != null) {
      setState(() {
        _isImportedTask = true;

        // Fill form fields with imported data
        _textController.text = widget.importedTaskData!['name'] ?? '';
        _descriptionController.text = widget.importedTaskData!['description'] ?? '';
        urgency = widget.importedTaskData!['urgency'] ?? 0;
        taskType = widget.importedTaskData!['taskType'] ?? 'regular';

        // Handle due date
        final importedDueDate = widget.importedTaskData!['dueDate'] as DateTime?;
        if (importedDueDate != null) {
          _dueDateController.text = importedDueDate.toString().split(' ')[0]; // YYYY-MM-DD format
        }

        // Handle recurrence
        if (taskType == 'recurrent') {
          repeatPeriod = widget.importedTaskData!['recurrenceInterval'];
        }

        // Handle subtasks
        final importedSubtasks = widget.importedTaskData!['subtasks'] as List<dynamic>? ?? [];
        subTasks = importedSubtasks.map((subtask) {
          final dueDateController = TextEditingController();
          final subtaskDueDate = subtask['dueDate'] as DateTime?;
          if (subtaskDueDate != null) {
            dueDateController.text = subtaskDueDate.toString().split(' ')[0];
          }

          return {
            'uid': UniqueKey().toString(),
            'name': TextEditingController(text: subtask['name'] ?? ''),
            'dueDate': dueDateController,
            'comments': List<String>.from(subtask['comments'] as List? ?? const []),
          };
        }).toList();

        _importedComments = List<String>.from(widget.importedTaskData!['comments'] as List? ?? const []);
      });

      // Show import notification
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Task imported successfully! Original export date: ${widget.importedTaskData!['originalExportDate'] ?? 'Unknown'}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  // Add this method to load template data
  Future<void> _loadTemplateData() async {
    if (widget.templateId != null) {
      try {
        final template = await widget._templatesService.getTemplateById(widget.templateId!);
        if (template != null) {
          setState(() {
            // Fill form fields with template data
            _textController.text = template.name;
            _descriptionController.text = template.description ?? '';

            // Handle subtasks
            subTasks = template.subtasks.map((subtask) {
              return {
                'uid': UniqueKey().toString(),
                'name': TextEditingController(text: subtask.name),
                'dueDate': TextEditingController(),
              };
            }).toList();
          });

          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Template loaded successfully'),
                backgroundColor: Colors.green,
                duration: const Duration(seconds: 2),
              ),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Failed to load template: $e'),
              backgroundColor: Colors.red,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }
    }
  }

  _onBack() {
    if (mounted && Navigator.canPop(context)) {
      Navigator.pop(context, true);
    } else {
      Navigator.pushNamedAndRemoveUntil(context, "/", (_) => false);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _descriptionController.dispose();
    _dueDateController.dispose();
    for (var subTask in subTasks) {
      (subTask['name'] as TextEditingController?)?.dispose();
      (subTask['dueDate'] as TextEditingController?)?.dispose();
    }
    _speech.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        title: Text(
          _isImportedTask
              ? context.tr('new_task.import_task')
              : widget.collectionId != null
                  ? (collection?.name ?? "Loading...")
                  : context.tr('tasks.new_task'),
          style: const TextStyle(color: Colors.white),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.arrow_circle_left_outlined),
            disabledColor: Colors.black38,
            onPressed: _onBack,
          ),
          IconButton(
            icon: const Icon(Icons.save),
            disabledColor: Colors.black38,
            onPressed: _addTask,
          ),
          IconButton(
            icon: Icon(_isListening ? Icons.mic : Icons.mic_none),
            color: _isListening ? Colors.red : null,
            onPressed: _toggleListening,
          ),
          IconButton(
            icon: const Icon(Icons.auto_awesome),
            onPressed: _aiBusy ? null : _aiFillTask,
          ),
        ],
      ),
      drawer: AppDrawer(),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: SingleChildScrollView(
          controller: _scrollController,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (widget.collectionId == null || widget.collectionId == -1) ...[
                Text(
                  context.tr('new_task.collection'),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey),
                ),
                SizedBox(
                  width: 230,
                  child: CollectionDropdown(
                    collections: allCollections,
                    selectedCollection: selectedCollection,
                    onChanged: (newCollection) {
                      setState(() {
                        selectedCollection = newCollection;
                      });
                    },
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: <Widget>[
                Expanded(
                  child: Text(
                    _isImportedTask ? context.tr('new_task.import_task') : context.tr('tasks.new_task'),
                    style: Theme.of(context)
                        .textTheme
                        .headlineMedium
                        ?.copyWith(fontWeight: FontWeight.bold, color: Colors.blueGrey, fontSize: 18),
                    textAlign: TextAlign.start,
                  ),
                ),
                SizedBox(
                  width: 230,
                  child: TaskTypeDropdown(
                    currentType: taskType,
                    onChanged: (newType) {
                      setState(() {
                        taskType = newType!;
                        if (taskType == 'regular') {
                          repeatPeriod = null;
                        } else {
                          for (var subTask in subTasks) {
                            (subTask['name'] as TextEditingController?)?.dispose();
                            (subTask['dueDate'] as TextEditingController?)?.dispose();
                          }
                          subTasks.clear();
                        }
                      });
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 20),
              Text(context.tr('new_task.title'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
              TaskNameField(controller: _textController),
              const SizedBox(height: 20),
              Text(context.tr('new_task.description'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
              TaskDescriptionField(controller: _descriptionController),
              const SizedBox(height: 20),
              Text(context.tr('new_task.importance'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
              UrgencyDropdown(
                selectedUrgency: urgency,
                onChanged: (newUrgency) {
                  setState(() {
                    urgency = newUrgency;
                  });
                },
              ),
              if (taskType == 'regular') ...[
                const SizedBox(height: 20),
                Text(context.tr('tasks.due_date'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                DatePickerField(label: '', controller: _dueDateController),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(context.tr('subtasks.subtasks'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                    IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: _addSubTask,
                    ),
                  ],
                ),
                ReorderableListView.builder(
                  key: const PageStorageKey('new_task_subtasks_list'),
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: subTasks.length,
                  onReorder: _onReorder,
                  buildDefaultDragHandles: false,
                  itemBuilder: (context, index) {
                    final subTask = subTasks[index];
                    return Dismissible(
                      key: ValueKey(subTask['uid'] as String),
                      direction: DismissDirection.horizontal,
                      dismissThresholds: const {
                        DismissDirection.startToEnd: 0.8,
                        DismissDirection.endToStart: 0.8,
                      },
                      movementDuration: const Duration(milliseconds: 300),
                      background: Container(
                        color: Colors.red,
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 20),
                        child: const Icon(Icons.delete, color: Colors.white),
                      ),
                      secondaryBackground: Container(
                        color: Colors.red,
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Icons.delete, color: Colors.white),
                      ),
                      confirmDismiss: (direction) async {
                        return await showDialog(
                          context: context,
                          builder: (BuildContext context) {
                            return AlertDialog(
                              title: const Text('Delete subtask?'),
                              content: const Text('This action cannot be undone.'),
                              actions: <Widget>[
                                TextButton(
                                  child: const Text('Cancel'),
                                  onPressed: () => Navigator.of(context).pop(false),
                                ),
                                TextButton(
                                  child: const Text('Delete'),
                                  onPressed: () => Navigator.of(context).pop(true),
                                ),
                              ],
                            );
                          },
                        );
                      },
                      onDismissed: (_) => _removeSubTask(index),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 8.0),
                                  child: Icon(Icons.drag_handle),
                                ),
                              ),
                              Expanded(
                                child: TextField(
                                  controller: subTask['name'] as TextEditingController,
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                        ],
                      ),
                    );
                  },
                ),
              ],
              if (taskType == 'recurrent') ...[
                const SizedBox(height: 20),
                Text(context.tr('new_task.frequency'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.blueGrey)),
                RepeatPeriodDropdown(
                  selectedPeriod: repeatPeriod,
                  onChanged: (newPeriod) {
                    setState(() {
                      repeatPeriod = newPeriod;
                    });
                  },
                ),
              ],
              SizedBox(height: MediaQuery.of(context).padding.bottom + 80),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://dummyjson.com',
);

void main() {
  runApp(const ProviderScope(child: ToyBoxApp()));
}

class ToyBoxApp extends StatelessWidget {
  const ToyBoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Magic Toy Box CRUD',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const ToyBoxScreen(),
    );
  }
}

// --- Model ---
class ToyItem {
  final String id;
  final String title;
  final bool completed;

  ToyItem({required this.id, required this.title, this.completed = false});

  factory ToyItem.fromJson(Map<String, dynamic> json) => ToyItem(
        id: json['id'].toString(),
        title: (json['todo'] ?? json['title'] ?? '') as String,
        completed: (json['completed'] ?? false) as bool,
      );
}

// --- Dio + API Providers ---
final dioProvider = Provider<Dio>((ref) {
  return Dio(
    BaseOptions(
      baseUrl: kApiBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
      headers: {
        'Content-Type': 'application/json',
        'Accept-Language': 'en-US,en;q=0.9',
      },
    ),
  );
});

final toyApiProvider = Provider<ToyApi>((ref) {
  return ToyApi(ref.watch(dioProvider));
});

class ToyApi {
  final Dio _dio;
  ToyApi(this._dio);

  Future<List<ToyItem>> readAll({int limit = 15}) async {
    final res = await _dio.get('/todos', queryParameters: {'limit': limit});
    final data = res.data;
    final list = (data is Map ? data['todos'] : data) as List<dynamic>;
    return list
        .take(limit)
        .map((e) => ToyItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ToyItem> create(String title) async {
    final res = await _dio.post(
      '/todos/add',
      data: {'todo': title, 'completed': false, 'userId': 1},
    );
    return ToyItem.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> update(String id, String title, bool completed) async {
    await _dio.put(
      '/todos/$id',
      data: {'todo': title, 'completed': completed},
    );
  }

  Future<void> delete(String id) async {
    await _dio.delete('/todos/$id');
  }
}

// --- Riverpod State (AsyncNotifier) ---
final toysProvider = AsyncNotifierProvider<ToysNotifier, List<ToyItem>>(
  ToysNotifier.new,
);

class ToysNotifier extends AsyncNotifier<List<ToyItem>> {
  ToyApi get _api => ref.read(toyApiProvider);

  @override
  Future<List<ToyItem>> build() async {
    return _api.readAll();
  }

  Future<void> refreshToys({int limit = 15}) async {
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _api.readAll(limit: limit));
  }

  Future<void> addToy(String title) async {
    final current = state.asData?.value ?? <ToyItem>[];
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final created = await _api.create(title);
      // DummyJSON simulates POST, so prepend locally to see it in the list.
      final localItem = ToyItem(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}',
        title: created.title.isEmpty ? title : created.title,
      );
      return [localItem, ...current];
    });
  }

  Future<void> renameToy(ToyItem item, String newTitle) async {
    final current = state.asData?.value ?? <ToyItem>[];
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      if (!item.id.startsWith('local_')) {
        await _api.update(item.id, newTitle, item.completed);
      }
      return current
          .map((e) => e.id == item.id
              ? ToyItem(id: e.id, title: newTitle, completed: e.completed)
              : e)
          .toList();
    });
  }

  Future<void> removeToy(ToyItem item) async {
    final current = state.asData?.value ?? <ToyItem>[];
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      if (!item.id.startsWith('local_')) {
        await _api.delete(item.id);
      }
      return current.where((e) => e.id != item.id).toList();
    });
  }
}

// --- UI Screen ---
class ToyBoxScreen extends ConsumerStatefulWidget {
  const ToyBoxScreen({super.key});

  @override
  ConsumerState<ToyBoxScreen> createState() => _ToyBoxScreenState();
}

class _ToyBoxScreenState extends ConsumerState<ToyBoxScreen> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _showRenameDialog(ToyItem item) async {
    final editController = TextEditingController(text: item.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename item'),
        content: TextField(controller: editController, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, editController.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    editController.dispose();
    if (newTitle != null && newTitle.isNotEmpty) {
      await ref.read(toysProvider.notifier).renameToy(item, newTitle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final toysAsync = ref.watch(toysProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Magic Toy Box'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.read(toysProvider.notifier).refreshToys(),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    decoration: const InputDecoration(
                      hintText: 'Add a new item...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () async {
                    final text = _controller.text.trim();
                    if (text.isEmpty) return;
                    _controller.clear();
                    await ref.read(toysProvider.notifier).addToy(text);
                  },
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
          Expanded(
            child: toysAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(child: Text('Error: $err')),
              data: (items) => ListView.builder(
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ListTile(
                    title: Text(item.title),
                    subtitle: Text('ID: ${item.id}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit),
                          onPressed: () => _showRenameDialog(item),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete),
                          onPressed: () =>
                              ref.read(toysProvider.notifier).removeToy(item),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
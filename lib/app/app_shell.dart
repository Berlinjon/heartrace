import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/library/import_page.dart';
import '../features/library/incoming_media_service.dart';
import '../features/player/mini_player_bar.dart';

/// 底部三标签外壳：资料库 / 收藏 / 设置，并在有播放曲目时展示迷你播放条，
/// 同时监听系统「用其他应用打开 / 分享」传入的音频与字幕文件。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  @override
  void initState() {
    super.initState();
    IncomingMediaChannel.setIncomingHandler(_handleIncomingPaths);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_checkInitialIncomingFiles());
    });
  }

  @override
  void dispose() {
    IncomingMediaChannel.setIncomingHandler(null);
    super.dispose();
  }

  Future<void> _checkInitialIncomingFiles() async {
    final paths = await IncomingMediaChannel.fetchInitialFiles();
    if (!mounted || paths.isEmpty) return;
    _handleIncomingPaths(paths);
  }

  void _handleIncomingPaths(List<String> paths) {
    if (!mounted) return;
    final payload = classifyIncomingFiles(paths);
    if (payload.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ImportPage(
          initialAudio: payload.audio,
          initialSubtitle: payload.subtitle,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    return Scaffold(
      body: shell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniPlayerBar(),
          NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: (i) =>
                shell.goBranch(i, initialLocation: i == shell.currentIndex),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.library_music_outlined),
                selectedIcon: Icon(Icons.library_music),
                label: '资料库',
              ),
              NavigationDestination(
                icon: Icon(Icons.star_outline),
                selectedIcon: Icon(Icons.star),
                label: '收藏',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: '设置',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

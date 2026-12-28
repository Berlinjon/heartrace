import 'package:material_ui/material_ui.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('资料库')),
      body: const Center(child: Text('还没有音频，导入功能将在下一阶段推出')),
    );
  }
}

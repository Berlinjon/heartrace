import 'package:material_ui/material_ui.dart';

import '../../core/settings/app_settings.dart';
import 'open_source_licenses.dart';

/// 开源组件许可证列表页面（与 docs/licenses.md 对应）。
class LicensesPage extends StatelessWidget {
  const LicensesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('开源组件许可证')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              '「听迹 · HearTrace」采用 100% 原创实现，并基于以下遵循 MIT / BSD 等可商用开源协议的组件构建（详见仓库 docs/licenses.md）：',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          const Divider(height: 1),
          for (var i = 0; i < kOpenSourceLicenses.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            ListTile(
              title: Text(kOpenSourceLicenses[i].name),
              subtitle: Text(kOpenSourceLicenses[i].purpose),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  kOpenSourceLicenses[i].license,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ],
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.description_outlined, size: 18),
              label: const Text('查看完整 Flutter 系统许可证声明'),
              onPressed: () => showLicensePage(
                context: context,
                applicationName: '听迹 · HearTrace',
                applicationVersion: kAppVersionDisplay,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

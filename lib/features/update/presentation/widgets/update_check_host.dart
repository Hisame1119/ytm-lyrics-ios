import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../app/router.dart';
import '../../data/update_checker.dart';
import '../../domain/update_models.dart';
import '../providers/update_providers.dart';

/// 起動時に1回だけ最新版を確認し、新しければポップアップを出すホスト。
///
/// Web 版は再デプロイで常に最新になるため対象外。取得失敗時は沈黙する。
class UpdateCheckHost extends ConsumerStatefulWidget {
  const UpdateCheckHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<UpdateCheckHost> createState() => _UpdateCheckHostState();

  @visibleForTesting
  static void resetCheckedForTest() => _UpdateCheckHostState._checked = false;
}

class _UpdateCheckHostState extends ConsumerState<UpdateCheckHost> {
  /// 起動1回に留めるガード。再生成されても再確認しない。
  static bool _checked = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb || _checked) return;
    _checked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    try {
      final info = await ref.read(packageInfoProvider.future);
      final currentBuild = int.tryParse(info.buildNumber);
      if (currentBuild == null) return;
      final checker = ref.read(updateCheckerProvider);
      final latest = await checker.check(currentBuildNumber: currentBuild);
      if (latest == null) return;
      final navigatorContext = ref
          .read(rootNavigatorKeyProvider)
          .currentContext;
      if (navigatorContext == null || !navigatorContext.mounted) return;
      final download = await showDialog<bool>(
        context: navigatorContext,
        builder: (context) => _UpdateDialog(latest: latest),
      );
      // 閉じ方を問わず、このビルドでは再表示しない。
      // 記憶に失敗してもダウンロード遷移は止めない。
      try {
        await checker.recordDismissed(latest.buildNumber);
      } catch (_) {}
      if (download == true) {
        await launchUrl(
          Uri.parse(downloadPageUrl),
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (_) {
      // 確認の失敗で起動体験を壊さない。
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _UpdateDialog extends StatelessWidget {
  const _UpdateDialog({required this.latest});

  final LatestVersion latest;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF17171F),
      title: const Text('新しいベータ版があります'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'バージョン ${latest.version}（ベータ版）が公開されています。',
            style: const TextStyle(fontSize: 13, color: Colors.white70),
          ),
          if (latest.commitTitle.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              latest.commitTitle,
              style: const TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('あとで'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('ダウンロード'),
        ),
      ],
    );
  }
}

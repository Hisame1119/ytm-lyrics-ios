import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../auth/presentation/providers/auth_providers.dart';

/// アカウント接続インジケータ付きの設定画面ボタン（ホーム・探索・ライブラリ共通）。
class AccountSettingsButton extends ConsumerWidget {
  const AccountSettingsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSignedIn = ref.watch(
      authControllerProvider.select((s) => s.isSignedIn),
    );
    return IconButton(
      tooltip: '設定・アカウント',
      onPressed: () => context.push('/settings'),
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.settings_outlined),
          if (isSignedIn)
            const Positioned(
              right: -2,
              top: -2,
              child: CircleAvatar(
                radius: 4,
                backgroundColor: Color(0xFF4ADE80),
              ),
            ),
        ],
      ),
    );
  }
}

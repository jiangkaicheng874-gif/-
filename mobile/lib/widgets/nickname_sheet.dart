import 'package:flutter/material.dart';

import '../state/ai_profile_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'xiaozhi.dart';

/// 登录成功后的「给它起个名字」卡片，可跳过
Future<void> showNicknameSheet(BuildContext context) async {
  final profile = AiProfileScope.of(context);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => _NicknameForm(profile: profile),
  );
}

class _NicknameForm extends StatefulWidget {
  const _NicknameForm({required this.profile});
  final AiProfileState profile;
  @override
  State<_NicknameForm> createState() => _NicknameFormState();
}

class _NicknameFormState extends State<_NicknameForm> {
  late final controller = TextEditingController(text: widget.profile.nickname);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext sheetContext) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.separator,
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                const Center(child: XiaozhiImage(height: 104)),
                const SizedBox(height: 12),
                Text('给你的 AI 同学起个名字',
                    style: AppText.title, textAlign: TextAlign.center),
                const SizedBox(height: 6),
                const Text(
                  '它会用这个名字陪你讲题。随时可以在「小知」页面改。',
                  style: AppText.footnote,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                SoftCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 8,
                    textAlign: TextAlign.center,
                    style: AppText.title.copyWith(fontSize: 20),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: '例如：小知',
                    ),
                    onSubmitted: (value) async {
                      await widget.profile.rename(value);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
                ),
                const SizedBox(height: 18),
                PrimaryButton(
                  label: '就叫这个名字',
                  onPressed: () async {
                    await widget.profile.rename(controller.text);
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () async {
                    await widget.profile.keepDefault();
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                  child: Text('暂时叫「${AiProfileState.defaultNickname}」',
                      style:
                          AppText.callout.copyWith(color: AppColors.secondary)),
                ),
              ],
            ),
          ),
        ),
      );
}

import 'package:flutter/material.dart';

import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/xiaozhi.dart';

/// 登录页：账号密码 → POST /auth/login，成功后由 AuthGate 按角色分流
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    await AuthScope.of(context).login(_username.text, _password.text);
  }

  void _useDemo(String username) {
    setState(() {
      _username.text = username;
      _password.text = 'Demo123456';
    });
  }

  Future<void> _editServer() async {
    final auth = AuthScope.of(context);
    final controller = TextEditingController(text: auth.api.baseUrl);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('服务器地址'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '接口前缀',
            hintText: 'http://10.0.2.2:8000/api/v1',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (result != null) await auth.changeBaseUrl(result);
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final message = auth.errorMessage ?? auth.noticeMessage;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight - 44),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: XiaozhiFloating(height: 132)),
                      const SizedBox(height: 10),
                      Text(
                        '不懂同学',
                        textAlign: TextAlign.center,
                        style: AppText.largeTitle.copyWith(fontSize: 30),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'AI 主动学习系统 · 以教促学',
                        textAlign: TextAlign.center,
                        style: AppText.footnote,
                      ),
                      const SizedBox(height: 26),
                      SoftCard(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: Column(
                          children: [
                            TextField(
                              controller: _username,
                              style: AppText.body,
                              autocorrect: false,
                              textInputAction: TextInputAction.next,
                              decoration: const InputDecoration(
                                border: InputBorder.none,
                                hintText: '账号',
                                prefixIcon: Icon(Icons.person_outline, size: 20, color: AppColors.secondary),
                              ),
                            ),
                            const Divider(height: 1, thickness: 0.5, color: AppColors.separator),
                            TextField(
                              controller: _password,
                              style: AppText.body,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: '密码',
                                prefixIcon: const Icon(Icons.lock_outline, size: 20, color: AppColors.secondary),
                                suffixIcon: IconButton(
                                  onPressed: () => setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                                    size: 20,
                                    color: AppColors.secondary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (message != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.red.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.error_outline, size: 18, color: AppColors.red),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(message, style: AppText.footnote.copyWith(color: AppColors.red)),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      PrimaryButton(
                        label: auth.busy ? '登录中…' : '登录',
                        onPressed: auth.busy ? null : _submit,
                      ),
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('演示账号', style: AppText.caption),
                          const SizedBox(width: 10),
                          Pressable(
                            onTap: () => _useDemo('demo_student'),
                            child: const Pill('学生', color: AppColors.blue),
                          ),
                          const SizedBox(width: 8),
                          Pressable(
                            onTap: () => _useDemo('demo_teacher'),
                            child: const Pill('教师', color: AppColors.green),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '密码均为 Demo123456，点击自动填入',
                        textAlign: TextAlign.center,
                        style: AppText.caption,
                      ),
                      const SizedBox(height: 24),
                      Center(
                        child: TextButton.icon(
                          onPressed: _editServer,
                          icon: const Icon(Icons.dns_outlined, size: 16),
                          label: Text(auth.api.baseUrl, style: AppText.caption),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

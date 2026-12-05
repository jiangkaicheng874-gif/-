import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AI 同学档案：目前只有昵称，后续可扩展头像、声音等。
class AiProfileState extends ChangeNotifier {
  static const String defaultNickname = '小知';
  static const String _nicknameKey = 'ai.nickname';

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  String _nickname = defaultNickname;
  bool _loaded = false;
  bool _named = false;

  String get nickname => _nickname;

  /// 本地偏好是否读取完成
  bool get loaded => _loaded;

  /// 用户还没给它起过名字（登录后弹一次卡片，可跳过）
  bool get needsNaming => _loaded && !_named;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_nicknameKey);
      if (saved != null && saved.trim().isNotEmpty) {
        _nickname = saved.trim();
        _named = true;
      }
    } catch (_) {
      // 读不到就用默认名
    } finally {
      _loaded = true;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> rename(String value) async {
    final name = value.trim();
    if (name.isEmpty) return;
    // 侧边栏和 tab 空间有限，限 8 个字
    _nickname = name.length > 8 ? name.substring(0, 8) : name;
    _named = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_nicknameKey, _nickname);
    } catch (_) {
      // 存不上也不影响本次会话
    }
  }

  /// 用户选择「就叫小知」：记为已确认，不再弹卡片
  Future<void> keepDefault() async {
    _named = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_nicknameKey, _nickname);
    } catch (_) {}
  }
}

class AiProfileScope extends InheritedNotifier<AiProfileState> {
  const AiProfileScope(
      {super.key, required AiProfileState state, required super.child})
      : super(notifier: state);

  static AiProfileState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AiProfileScope>()?.notifier;

  static AiProfileState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AiProfileScope>();
    assert(scope != null, 'AiProfileScope 未挂载在组件树上');
    return scope!.notifier!;
  }
}

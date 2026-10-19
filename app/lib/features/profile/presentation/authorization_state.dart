import 'package:flutter/foundation.dart';

/// 业务说明的会话内选择，不代表系统权限或高德服务同意
enum ExplanationDecision { undecided, agreed, deferred, withdrawn }

/// 系统状态独立于业务说明，未知状态不能推断成拒绝或授权
enum SystemPermissionStatus {
  unknown,
  authorized,
  denied,
  restricted,
  unavailable,
}

enum AuthorizationCapability { location, background, mapService, localData }

extension ExplanationDecisionLabel on ExplanationDecision {
  String get label => switch (this) {
    ExplanationDecision.undecided => '未决定',
    ExplanationDecision.agreed => '已同意业务说明',
    ExplanationDecision.deferred => '稍后处理，未同意',
    ExplanationDecision.withdrawn => '已撤回业务同意',
  };
}

extension SystemPermissionStatusLabel on SystemPermissionStatus {
  String get label => switch (this) {
    SystemPermissionStatus.unknown => '系统权限暂无法读取',
    SystemPermissionStatus.authorized => '系统权限已授权',
    SystemPermissionStatus.denied => '系统权限未允许',
    SystemPermissionStatus.restricted => '系统权限受限',
    SystemPermissionStatus.unavailable => '当前设备暂不支持',
  };

  String get guidance => switch (this) {
    SystemPermissionStatus.unknown => '本页暂无法读取系统权限，请在系统设置中查看。',
    SystemPermissionStatus.authorized => '系统权限不代表已开启记录，也不保证后台持续运行。',
    SystemPermissionStatus.denied => '需要时可在系统设置中调整，不影响浏览已有本机记录。',
    SystemPermissionStatus.restricted => '可能受系统策略或设备管理限制，请在系统设置中核对。',
    SystemPermissionStatus.unavailable => '当前设备暂不支持此功能，可继续浏览本机记录。',
  };
}

/// 仅保存本次应用运行的说明选择，不读数据库、原生通道或网络
class AuthorizationSession extends ChangeNotifier {
  AuthorizationSession({
    required this.platform,
    this.isWeb = false,
    Map<AuthorizationCapability, SystemPermissionStatus> permissionStates =
        const {},
  }) : _permissionStates = Map.unmodifiable(permissionStates);

  final TargetPlatform platform;
  final bool isWeb;
  // 仅供具有可靠来源的只读状态注入，生产入口不传入推测状态
  final Map<AuthorizationCapability, SystemPermissionStatus> _permissionStates;
  final Map<AuthorizationCapability, ExplanationDecision> _decisions = {};

  bool get supportsAndroidSettings =>
      !isWeb && platform == TargetPlatform.android;

  ExplanationDecision decisionFor(AuthorizationCapability capability) =>
      _decisions[capability] ?? ExplanationDecision.undecided;

  SystemPermissionStatus permissionFor(AuthorizationCapability capability) =>
      _permissionStates[capability] ??
      (supportsAndroidSettings
          ? SystemPermissionStatus.unknown
          : SystemPermissionStatus.unavailable);

  int get agreedCount => AuthorizationCapability.values
      .where(
        (capability) => decisionFor(capability) == ExplanationDecision.agreed,
      )
      .length;

  void decide(
    AuthorizationCapability capability,
    ExplanationDecision decision,
  ) {
    _decisions[capability] = decision;
    notifyListeners();
  }

  // 稍后仅标记尚未决定的说明，不覆盖已同意或已撤回的选择
  void deferUndecided() {
    for (final capability in AuthorizationCapability.values) {
      if (decisionFor(capability) == ExplanationDecision.undecided) {
        _decisions[capability] = ExplanationDecision.deferred;
      }
    }
    notifyListeners();
  }
}

import Foundation
import LocalAuthentication

/// 生物识别封装：只回答「设备能不能验」与「验一次是否通过」，
/// 不碰设置、不弹 UI（锁屏页负责界面）。
///
/// 验证策略用 `.deviceOwnerAuthentication`：优先 Face ID / 指纹，失败可回退到
/// 系统密码。这与 Flutter 版 `local_auth` 的默认行为（允许设备凭据）一致，
/// 也避免 Face ID 不可用时把人锁在门外。
enum BiometricAuthenticator {
    enum Failure: Error, Sendable, Equatable {
        /// 设备没有可用的生物识别或密码
        case unavailable
        /// 用户取消 / 验证失败 / 回退到密码也没过
        case failed
    }

    /// 是否有可用的生物识别（Face ID / Touch ID）。设置页用它决定开关是否可点。
    static func hasBiometrics() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    /// 设备是否至少有一种解锁方式（生物识别或密码）。锁屏页据此决定是否自动拉起。
    static func canAuthenticate() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// 验证一次。成功后由调用方标记会话已解锁（这里不碰设置）。
    static func authenticate(reason: String) async throws {
        guard canAuthenticate() else { throw Failure.unavailable }
        let context = LAContext()
        let passed: Bool
        do {
            passed = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: reason
            )
        } catch {
            throw Failure.failed
        }
        guard passed else { throw Failure.failed }
    }
}

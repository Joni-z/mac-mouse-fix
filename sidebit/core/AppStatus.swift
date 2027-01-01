import Foundation

public enum MouseState: Equatable, Sendable {
    case missing
    case several
    case found
    case wrongConnection
    case native
    case unknownFormat
    case lookalike
}

public enum MouseFixState: Equatable, Sendable {
    case notInstalled, notRunning, notListening, listening
}

public enum StepAction: Equatable, Sendable {
    case useLookalike, allowInput, allowOutput, relaunch, openMouseFix, getMouseFix, copyDiagnostics

    public var label: String {
        switch self {
        case .useLookalike: return "就是这只"
        case .allowInput, .allowOutput: return "去允许"
        case .relaunch: return "重新启动"
        case .openMouseFix: return "打开它"
        case .getMouseFix: return "去下载"
        case .copyDiagnostics: return "复制诊断信息"
        }
    }
}

public struct SetupStep: Equatable, Sendable {
    public enum Mark: Equatable, Sendable { case done, attention, waiting }
    public var mark: Mark
    public var title: String
    public var detail: String
    public var action: StepAction?
}

/// Everything the window needs to know, and the wording derived from it.
public struct AppStatus: Equatable, Sendable {
    public var isInstalled = true
    public var isPaused = false
    public var mouse = MouseState.missing
    public var inputAllowed = false
    /// The user was already sent to the settings, but macOS still reports "not allowed".
    public var inputRequested = false
    public var isOpen = false
    public var openError: String?
    public var reports = 0
    public var hasFormatProblem = false
    public var presses: [SideButton: Int] = [:]
    public var outputAllowed = false
    public var outputRequested = false
    public var mouseFix = MouseFixState.notInstalled

    public init() {}

    private var sawAny: Bool { SideButton.allCases.contains { (presses[$0] ?? 0) > 0 } }
    private var sawBoth: Bool { SideButton.allCases.allSatisfy { (presses[$0] ?? 0) > 0 } }
    /// Enough pointer movement that a missing side button is suspicious rather than early.
    private var shouldHaveSeenButtons: Bool { reports > 500 && !sawAny }

    public var isForwarding: Bool {
        isInstalled && !isPaused && mouse == .found && isOpen && outputAllowed && !hasFormatProblem
    }

    /// Something only the user can fix once, as opposed to a mouse that is merely switched off.
    public var needsSetup: Bool { !isInstalled || !inputAllowed || !outputAllowed }

    public var steps: [SetupStep] { [installStep, mouseStep, inputStep, testStep, outputStep, mouseFixStep] }

    private var installStep: SetupStep {
        isInstalled
            ? SetupStep(mark: .done, title: "SideBit 已放进「应用程序」", detail: "")
            : SetupStep(mark: .attention, title: "先把 SideBit 放进「应用程序」文件夹",
                        detail: "请退出 SideBit，把它拖进「应用程序」，再从那里打开。否则权限会失效。")
    }

    private var mouseStep: SetupStep {
        switch mouse {
        case .found:
            return SetupStep(mark: .done, title: "已找到鼠标", detail: "OE909 正在使用蓝牙连接。")
        case .missing:
            return SetupStep(mark: isInstalled ? .attention : .waiting, title: "还没找到 OE909",
                             detail: "请把鼠标切到蓝牙模式，并在「系统设置 → 蓝牙」里连接它。")
        case .several:
            return SetupStep(mark: .attention, title: "找到了不止一只 OE909",
                             detail: "为避免弄错，请只保留一只连接。")
        case .wrongConnection:
            return SetupStep(mark: .attention, title: "鼠标现在没有使用蓝牙",
                             detail: "它正通过接收器或数据线连接，SideBit 不需要工作。想用蓝牙时把鼠标切过去即可。")
        case .native:
            return SetupStep(mark: .done, title: "这只鼠标不需要 SideBit",
                             detail: "macOS 已经能直接识别它的侧键，可以退出 SideBit。")
        case .unknownFormat:
            return SetupStep(mark: .attention, title: "这只鼠标的数据格式和预期不同",
                             detail: "SideBit 没有转发任何按键。请把诊断信息发给开发者。", action: .copyDiagnostics)
        case .lookalike:
            return SetupStep(mark: .attention, title: "找到一只很像 OE909 的蓝牙鼠标",
                             detail: "它的名称或型号编号和已知的不同。如果这就是你的 OE909，请点右边的按钮。",
                             action: .useLookalike)
        }
    }

    private var inputStep: SetupStep {
        if inputAllowed {
            if let openError {
                return SetupStep(mark: .attention, title: "读不到鼠标数据",
                                 detail: "\(openError) 可以先重新启动 SideBit 试试。", action: .relaunch)
            }
            return SetupStep(mark: .done, title: "已允许读取鼠标（输入监控）", detail: "")
        }
        let ready = isInstalled
        return SetupStep(
            mark: ready ? .attention : .waiting, title: "允许 SideBit 读取鼠标",
            detail: inputRequested
                ? "在「输入监控」里打开 SideBit，然后点右边重新启动。"
                : "系统会要求打开「输入监控」。SideBit 只读这只鼠标，不读键盘。",
            action: !ready ? nil : (inputRequested ? .relaunch : .allowInput)
        )
    }

    private var testStep: SetupStep {
        let title = "按一下两个侧键"
        guard isOpen, mouse == .found else {
            return SetupStep(mark: .waiting, title: title, detail: "完成上面几步后，在这里测试。")
        }
        if hasFormatProblem {
            return SetupStep(mark: .attention, title: "收到的数据和预期不同",
                             detail: "SideBit 已停止转发。请把诊断信息发给开发者。", action: .copyDiagnostics)
        }
        if sawBoth { return SetupStep(mark: .done, title: "两个侧键都能读到", detail: "") }
        // Set up on an earlier launch: testing again is optional.
        if outputAllowed { return SetupStep(mark: .waiting, title: title, detail: "想测试的话，按下时下面的计数会增加。") }
        if sawAny {
            return SetupStep(mark: .attention, title: title, detail: "读到一个了，再按一下另一个。")
        }
        if reports == 0 {
            return SetupStep(mark: .attention, title: title, detail: "先移动一下鼠标，再分别按两个侧键。")
        }
        if shouldHaveSeenButtons {
            return SetupStep(mark: .attention, title: title,
                             detail: "鼠标数据正常，但还没有侧键信号。如果你已经按过，请把诊断信息发给开发者。",
                             action: .copyDiagnostics)
        }
        return SetupStep(mark: .attention, title: title, detail: "鼠标数据正常，请分别按两个侧键。")
    }

    private var outputStep: SetupStep {
        if outputAllowed {
            return SetupStep(mark: .done, title: "已允许发送按键（辅助功能）", detail: "")
        }
        // Asking for this only makes sense once the input half is known to work.
        guard isInstalled, sawAny else {
            return SetupStep(mark: .waiting, title: "允许 SideBit 发送侧键", detail: "读到侧键后再做这一步。")
        }
        return SetupStep(
            mark: .attention, title: "允许 SideBit 发送侧键",
            detail: outputRequested
                ? "在「辅助功能」里打开 SideBit。这里会自动更新。"
                : "系统会要求打开「辅助功能」，这样 Mac Mouse Fix 才能收到侧键。",
            action: .allowOutput
        )
    }

    private var mouseFixStep: SetupStep {
        switch mouseFix {
        case .notInstalled:
            return SetupStep(mark: .attention, title: "没有找到 Mac Mouse Fix",
                             detail: "侧键的具体动作由它来执行。", action: .getMouseFix)
        case .notRunning:
            return SetupStep(mark: .attention, title: "Mac Mouse Fix 没有启用",
                             detail: "请打开它，并确认主开关已开启。", action: .openMouseFix)
        case .notListening where mouse == .found:
            return SetupStep(mark: .attention, title: "Mac Mouse Fix 现在没有监听侧键",
                             detail: "请在它的「按键」页面给鼠标中键也保留一个动作，侧键的动作才会生效。",
                             action: .openMouseFix)
        case .notListening:
            return SetupStep(mark: .waiting, title: "Mac Mouse Fix 正在运行", detail: "连上鼠标后再检查。")
        case .listening:
            return SetupStep(mark: .done, title: "Mac Mouse Fix 正在监听",
                             detail: "在它的「按键」页面设置 Button 4 和 Button 5。")
        }
    }

    public var headline: String {
        if !isInstalled { return installStep.title }
        if isPaused { return "已暂停" }
        if mouse != .found { return mouseStep.title }
        if !isHealthy, let blocker = steps.first(where: { $0.mark == .attention }) { return blocker.title }
        return "正在工作"
    }

    /// Everything is in place and side button clicks reach Mac Mouse Fix.
    public var isHealthy: Bool { isForwarding && mouseFix == .listening }
}

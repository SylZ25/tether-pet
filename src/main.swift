// Tether — A lightweight macOS focus companion.
// Source is every .swift file in this folder: build with ../build.sh.

import AVFoundation
import Cocoa
import CryptoKit
import Foundation
import ServiceManagement
import UniformTypeIdentifiers

// MARK: - Models

enum PetPose: String {
    case idle
    case left
    case right
    case backspace
    case exclaim
    case question
}

enum PetMode: String {
    case auto
    case pomodoro
    case idle
    case typing
    case backspace
    case exclaim
    case question
}

enum PomodoroPhase: String, Codable {
    case focus
    case shortBreak
    case longBreak
}

enum PomodoroStatus: String {
    case idle
    case running
    case paused
    case finished
}

enum PlayMode: String, Codable {
    case list
    case single
    case shuffle
}

struct PomodoroConfig: Codable {
    var focusMinutes: Int = 25
    var shortBreakMinutes: Int = 5
    var longBreakMinutes: Int = 15
    var longBreakInterval: Int = 4
    var completedCount: Int = 0
    var musicDir: String = ""
    var volume: Float = 0.72
    var playMode: PlayMode = .list
    var chimeEnabled: Bool = true
    var pauseMusicOnBreak: Bool = false

    // Window & look, kept across restarts
    var language: String = "auto"
    var petSize: Double = 180
    var showBubble: Bool = true
    var clickThrough: Bool = false
    var windowX: Double?
    var windowY: Double?

    init() {}

    /// Missing keys keep their defaults, so adding a setting never resets an older file.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = PomodoroConfig()
        focusMinutes = (try? c.decodeIfPresent(Int.self, forKey: .focusMinutes)) ?? nil ?? d.focusMinutes
        shortBreakMinutes = (try? c.decodeIfPresent(Int.self, forKey: .shortBreakMinutes)) ?? nil ?? d.shortBreakMinutes
        longBreakMinutes = (try? c.decodeIfPresent(Int.self, forKey: .longBreakMinutes)) ?? nil ?? d.longBreakMinutes
        longBreakInterval = max(1, (try? c.decodeIfPresent(Int.self, forKey: .longBreakInterval)) ?? nil ?? d.longBreakInterval)
        completedCount = (try? c.decodeIfPresent(Int.self, forKey: .completedCount)) ?? nil ?? d.completedCount
        musicDir = (try? c.decodeIfPresent(String.self, forKey: .musicDir)) ?? nil ?? d.musicDir
        volume = (try? c.decodeIfPresent(Float.self, forKey: .volume)) ?? nil ?? d.volume
        playMode = (try? c.decodeIfPresent(PlayMode.self, forKey: .playMode)) ?? nil ?? d.playMode
        chimeEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .chimeEnabled)) ?? nil ?? d.chimeEnabled
        pauseMusicOnBreak = (try? c.decodeIfPresent(Bool.self, forKey: .pauseMusicOnBreak)) ?? nil ?? d.pauseMusicOnBreak
        language = (try? c.decodeIfPresent(String.self, forKey: .language)) ?? nil ?? d.language
        petSize = (try? c.decodeIfPresent(Double.self, forKey: .petSize)) ?? nil ?? d.petSize
        showBubble = (try? c.decodeIfPresent(Bool.self, forKey: .showBubble)) ?? nil ?? d.showBubble
        clickThrough = (try? c.decodeIfPresent(Bool.self, forKey: .clickThrough)) ?? nil ?? d.clickThrough
        windowX = (try? c.decodeIfPresent(Double.self, forKey: .windowX)) ?? nil
        windowY = (try? c.decodeIfPresent(Double.self, forKey: .windowY)) ?? nil
    }
}

struct AudioTrack: Equatable {
    let url: URL
    let title: String
}

enum BubbleStyle {
    case normal
    case attention
    case error
    case done
}

// MARK: - Palette

enum Theme {
    static let accentFocus = NSColor(calibratedRed: 0.42, green: 0.72, blue: 0.98, alpha: 1.0)
    static let accentFocusFill = NSColor(calibratedRed: 0.30, green: 0.61, blue: 0.91, alpha: 0.92)
    static let accentBreak = NSColor(calibratedRed: 0.38, green: 0.84, blue: 0.60, alpha: 1.0)
    static let accentBreakFill = NSColor(calibratedRed: 0.24, green: 0.71, blue: 0.46, alpha: 0.92)
    static let attention = NSColor(calibratedRed: 0.98, green: 0.74, blue: 0.28, alpha: 1.0)
    static let error = NSColor(calibratedRed: 0.96, green: 0.42, blue: 0.45, alpha: 1.0)
    static let textPrimary = NSColor(white: 1.0, alpha: 0.94)
    static let textSecondary = NSColor(white: 1.0, alpha: 0.60)
    static let textMuted = NSColor(white: 1.0, alpha: 0.36)
    static let hairline = NSColor(white: 1.0, alpha: 0.11)
    static let pillBg = NSColor(white: 1.0, alpha: 0.08)
    static let dotIdle = NSColor(white: 1.0, alpha: 0.24)
}

// MARK: - Custom Minimal Controls

final class ThinBarSlider: NSView {
    var value: Double = 0 {
        didSet {
            value = min(1, max(0, value))
            needsDisplay = true
        }
    }
    var fillColor: NSColor = Theme.accentFocus {
        didSet { needsDisplay = true }
    }
    var onSeek: ((Double, Bool) -> Void)?
    private var isDragging = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let trackH: CGFloat = 3
        let trackY = (bounds.height - trackH) / 2
        let trackRect = NSRect(x: 0, y: trackY, width: bounds.width, height: trackH)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: trackH / 2, yRadius: trackH / 2)
        NSColor(white: 1.0, alpha: 0.15).setFill()
        trackPath.fill()

        let fillW = max(0, bounds.width * CGFloat(value))
        if fillW > 0 {
            let fillRect = NSRect(x: 0, y: trackY, width: fillW, height: trackH)
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: trackH / 2, yRadius: trackH / 2)
            fillColor.setFill()
            fillPath.fill()
        }

        if isDragging || value > 0 {
            let dotR: CGFloat = isDragging ? 4.5 : 3.2
            let cx = min(max(dotR, fillW), bounds.width - dotR)
            let cy = bounds.height / 2
            let dotRect = NSRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)
            let dotPath = NSBezierPath(ovalIn: dotRect)
            NSColor.white.withAlphaComponent(isDragging ? 0.98 : 0.85).setFill()
            dotPath.fill()
        }
    }

    private func updateFromEvent(_ event: NSEvent, finished: Bool) {
        let loc = convert(event.locationInWindow, from: nil)
        let ratio = bounds.width > 0 ? Double(loc.x / bounds.width) : 0
        value = min(1, max(0, ratio))
        onSeek?(value, finished)
    }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        updateFromEvent(event, finished: false)
    }

    override func mouseDragged(with event: NSEvent) {
        updateFromEvent(event, finished: false)
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        updateFromEvent(event, finished: true)
        needsDisplay = true
    }
}

final class MinimalIconButton: NSButton {
    private var tracking: NSTrackingArea?
    private var hovered = false

    init(symbol: String, pointSize: CGFloat = 12, weight: NSFont.Weight = .medium, tooltip: String = "") {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 6
        toolTip = tooltip
        setSymbol(symbol, pointSize: pointSize, weight: weight)
        contentTintColor = Theme.textPrimary
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSymbol(_ name: String, pointSize: CGFloat = 12, weight: NSFont.Weight = .medium) {
        let cfg = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        image = NSImage(systemSymbolName: name, accessibilityDescription: toolTip)?.withSymbolConfiguration(cfg)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        tracking = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        if let t = tracking { addTrackingArea(t) }
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.10).cgColor
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}

final class PillButton: NSButton {
    var activeFill: NSColor = Theme.accentFocusFill
    var activeText: NSColor = .white
    var inactiveText: NSColor = Theme.textSecondary
    var isSelectedPill: Bool = false {
        didSet { updateAppearance() }
    }

    init(title: String, fontSize: CGFloat = 11, weight: NSFont.Weight = .medium) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        wantsLayer = true
        layer?.cornerRadius = 8
        font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        updateAppearance()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateAppearance() {
        let color = isSelectedPill ? activeText : inactiveText
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font ?? NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: color,
                .paragraphStyle: style,
            ]
        )
        layer?.backgroundColor = isSelectedPill ? activeFill.cgColor : NSColor.clear.cgColor
    }
}

// MARK: - Glass Card Base

class GlassCardView: NSVisualEffectView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        material = .hudWindow
        blendingMode = .behindWindow
        state = .active
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.cornerRadius = 15
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = Theme.hairline.cgColor
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Agent Status Side Box (Shown in Pomodoro Mode Only When Active)

final class AgentStatusBoxView: GlassCardView {
    var onDismissClick: (() -> Void)?

    private let headerLabel = NSTextField(labelWithString: "AGENTS")
    private let summaryLabel = NSTextField(labelWithString: "")
    private let divider = NSView()
    private let stack = NSStackView()

    private struct RowViews {
        let container: NSView
        let dot: NSView
        let nameLabel: NSTextField
        let statusLabel: NSTextField
    }

    /// One row per agent id, created the first time that agent shows up.
    private var rows: [String: RowViews] = [:]
    private(set) var visibleRowCount: Int = 0
    static let maxRows = 5

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer?.cornerRadius = 14
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        headerLabel.font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        headerLabel.textColor = Theme.textMuted
        headerLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(headerLabel)

        summaryLabel.font = NSFont.systemFont(ofSize: 10, weight: .medium)
        summaryLabel.textColor = Theme.textSecondary
        summaryLabel.alignment = .right
        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(summaryLabel)

        divider.wantsLayer = true
        divider.layer?.backgroundColor = Theme.hairline.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        addSubview(divider)

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            headerLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            headerLabel.topAnchor.constraint(equalTo: topAnchor, constant: 9),

            summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            summaryLabel.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),

            divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            divider.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 6),
            divider.heightAnchor.constraint(equalToConstant: 1),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8),
        ])
    }

    private func makeRow() -> RowViews {
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false

        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.cornerRadius = 3
        dot.layer?.backgroundColor = Theme.dotIdle.cgColor
        dot.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(dot)

        let name = NSTextField(labelWithString: "")
        name.font = NSFont.systemFont(ofSize: 11, weight: .medium)
        name.textColor = Theme.textPrimary
        name.lineBreakMode = .byTruncatingTail
        name.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(name)

        let status = NSTextField(labelWithString: "")
        status.font = NSFont.systemFont(ofSize: 10.5, weight: .regular)
        status.textColor = Theme.textSecondary
        status.alignment = .right
        status.lineBreakMode = .byTruncatingTail
        status.translatesAutoresizingMaskIntoConstraints = false
        row.addSubview(status)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 18),
            dot.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            dot.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            dot.widthAnchor.constraint(equalToConstant: 6),
            dot.heightAnchor.constraint(equalToConstant: 6),

            name.leadingAnchor.constraint(equalTo: dot.trailingAnchor, constant: 6),
            name.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            name.widthAnchor.constraint(lessThanOrEqualToConstant: 80),

            status.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 4),
            status.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            status.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        return RowViews(container: row, dot: dot, nameLabel: name, statusLabel: status)
    }

    func requiredHeight(for activeCount: Int) -> CGFloat {
        let n = min(activeCount, Self.maxRows)
        guard n > 0 else { return 0 }
        return 36 + CGFloat(n) * 18 + CGFloat(max(0, n - 1)) * 6 + 10
    }

    func update(statuses: [ActiveStatus]) -> Int {
        let shown = Array(statuses.prefix(Self.maxRows))
        visibleRowCount = shown.count

        if statuses.contains(where: { $0.state == "waiting" }) {
            summaryLabel.stringValue = L10n.t("agents.needs_you")
            summaryLabel.textColor = Theme.attention
        } else if statuses.contains(where: { $0.state == "backspace" }) {
            summaryLabel.stringValue = L10n.t("agents.error")
            summaryLabel.textColor = Theme.error
        } else if !statuses.isEmpty {
            summaryLabel.stringValue = L10n.t("agents.active", ["n": "\(statuses.count)"])
            summaryLabel.textColor = Theme.accentFocus
        } else {
            summaryLabel.stringValue = ""
        }

        // Rebuild the stack in priority order; rows are reused per agent.
        let order = shown.map { $0.agentID }
        let current = stack.arrangedSubviews
        let wanted = order.compactMap { rows[$0]?.container }
        if current != wanted || wanted.count != order.count {
            current.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
            for id in order {
                let r = rows[id] ?? makeRow()
                rows[id] = r
                stack.addArrangedSubview(r.container)
                r.container.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
        }

        for st in shown {
            guard let r = rows[st.agentID] else { continue }
            r.nameLabel.stringValue = st.agentLabel
            let color: NSColor
            let text: String
            switch st.state {
            case "waiting": color = Theme.attention; text = L10n.t("agents.row.waiting")
            case "backspace": color = Theme.error; text = L10n.t("agents.row.error")
            case "done": color = Theme.accentBreak; text = L10n.t("agents.row.done")
            case "typing": color = Theme.accentFocus; text = L10n.t("agents.row.typing")
            default: color = Theme.attention; text = L10n.t("agents.row.thinking")
            }
            r.dot.layer?.backgroundColor = color.cgColor
            r.statusLabel.stringValue = text
            r.statusLabel.textColor = st.state == "thinking" ? Theme.textSecondary : color
        }
        return statuses.count
    }

    override func mouseUp(with event: NSEvent) {
        onDismissClick?()
    }
}

// MARK: - Pomodoro + Local Music Card

final class PomodoroCardView: GlassCardView {
    var onPhaseSelect: ((PomodoroPhase) -> Void)?
    var onStartPause: (() -> Void)?
    var onReset: (() -> Void)?
    var onSkip: (() -> Void)?
    var onSettingsMenu: ((NSView) -> Void)?

    var onPickMusic: (() -> Void)?
    var onDropURLs: (([URL]) -> Void)?
    var onShowPlaylist: ((NSView) -> Void)?
    var onPlayPauseMusic: (() -> Void)?
    var onPrevTrack: (() -> Void)?
    var onNextTrack: (() -> Void)?
    var onCyclePlayMode: (() -> Void)?
    var onSeekMusic: ((Double, Bool) -> Void)?
    var onVolumeChange: ((Float) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?

    private var hoverTracking: NSTrackingArea?

    // Compact (clock-only) view when not hovered
    private let compactContainer = NSView()
    private let compactDot = NSView()
    private let compactClockLabel = NSTextField(labelWithString: "25:00")
    private let compactMusicNote = NSTextField(labelWithString: "♪")
    private let compactProgressTrack = NSView()
    private let compactProgressFill = NSView()
    private var compactProgressWidth: NSLayoutConstraint?

    // Expanded (full controls + music) view when hovered
    private let expandedContainer = NSView()
    private let focusPill = PillButton(title: L10n.t("card.focus"))
    private let shortPill = PillButton(title: L10n.t("card.short"))
    private let longPill = PillButton(title: L10n.t("card.long"))
    private let countLabel = NSTextField(labelWithString: "")
    private let settingsBtn = MinimalIconButton(symbol: "slider.horizontal.3", pointSize: 11.5, tooltip: L10n.t("tip.settings"))

    private let timerLabel = NSTextField(labelWithString: "25:00")
    private let startBtn = PillButton(title: L10n.t("card.start_focus"), fontSize: 12, weight: .semibold)
    private let resetBtn = MinimalIconButton(symbol: "arrow.counterclockwise", pointSize: 11.5, tooltip: L10n.t("tip.reset"))
    private let skipBtn = MinimalIconButton(symbol: "forward.end", pointSize: 11.5, tooltip: L10n.t("tip.skip"))

    private let progressTrack = NSView()
    private let progressFill = NSView()
    private var progressFillWidth: NSLayoutConstraint?

    private let divider = NSView()

    private let trackBtn = NSButton(frame: .zero)
    private let timeLabel = NSTextField(labelWithString: "00:00 / 00:00")
    private let importBtn = MinimalIconButton(symbol: "folder.badge.plus", pointSize: 12, tooltip: L10n.t("tip.import"))

    private let seekBar = ThinBarSlider()

    private let prevBtn = MinimalIconButton(symbol: "backward.fill", pointSize: 11, tooltip: L10n.t("tip.prev"))
    private let playMusicBtn = MinimalIconButton(symbol: "play.fill", pointSize: 13, tooltip: L10n.t("tip.play"))
    private let nextBtn = MinimalIconButton(symbol: "forward.fill", pointSize: 11, tooltip: L10n.t("tip.next"))
    private let modeBtn = MinimalIconButton(symbol: "repeat", pointSize: 11, tooltip: L10n.t("tip.mode"))
    private let volIcon = NSImageView()
    private let volBar = ThinBarSlider()

    private var dragStartScreenPoint: NSPoint?
    private var windowStartOrigin: NSPoint?
    private var didDrag = false
    private(set) var isDraggingWindow = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
        setupUI()
        setExpanded(false, animated: false)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        windowStartOrigin = window?.frame.origin
        didDrag = false
        isDraggingWindow = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startScreen = dragStartScreenPoint,
              let startOrigin = windowStartOrigin,
              let win = window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - startScreen.x
        let dy = current.y - startScreen.y
        if hypot(dx, dy) > 4 {
            didDrag = true
            win.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragStartScreenPoint = nil
        windowStartOrigin = nil
        didDrag = false
        isDraggingWindow = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = hoverTracking { removeTrackingArea(t) }
        hoverTracking = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        if let t = hoverTracking { addTrackingArea(t) }
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChanged?(false)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        layer?.borderColor = Theme.accentFocus.withAlphaComponent(0.75).cgColor
        onHoverChanged?(true)
        return .copy
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        if expanded {
            expandedContainer.isHidden = false
        } else {
            compactContainer.isHidden = false
        }
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.compactContainer.animator().alphaValue = expanded ? 0 : 1
                self.expandedContainer.animator().alphaValue = expanded ? 1 : 0
            }, completionHandler: {
                self.compactContainer.isHidden = expanded
                self.expandedContainer.isHidden = !expanded
            })
        } else {
            compactContainer.alphaValue = expanded ? 0 : 1
            expandedContainer.alphaValue = expanded ? 1 : 0
            compactContainer.isHidden = expanded
            expandedContainer.isHidden = !expanded
        }
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        layer?.borderColor = Theme.hairline.cgColor
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        layer?.borderColor = Theme.hairline.cgColor
        let classes: [AnyClass] = [NSURL.self]
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = sender.draggingPasteboard.readObjects(forClasses: classes, options: options) as? [URL],
              !urls.isEmpty else {
            return false
        }
        onDropURLs?(urls)
        return true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        compactContainer.translatesAutoresizingMaskIntoConstraints = false
        expandedContainer.translatesAutoresizingMaskIntoConstraints = false
        addSubview(compactContainer)
        addSubview(expandedContainer)

        NSLayoutConstraint.activate([
            compactContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            compactContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            compactContainer.topAnchor.constraint(equalTo: topAnchor),
            compactContainer.bottomAnchor.constraint(equalTo: bottomAnchor),

            expandedContainer.leadingAnchor.constraint(equalTo: leadingAnchor),
            expandedContainer.trailingAnchor.constraint(equalTo: trailingAnchor),
            expandedContainer.topAnchor.constraint(equalTo: topAnchor),
            expandedContainer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        // Compact Clock-Only UI
        compactDot.wantsLayer = true
        compactDot.layer?.cornerRadius = 3
        compactDot.layer?.backgroundColor = Theme.dotIdle.cgColor
        compactDot.translatesAutoresizingMaskIntoConstraints = false

        compactClockLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 28, weight: .semibold)
        compactClockLabel.textColor = Theme.textPrimary
        compactClockLabel.translatesAutoresizingMaskIntoConstraints = false

        compactMusicNote.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        compactMusicNote.textColor = Theme.accentFocus.withAlphaComponent(0.75)
        compactMusicNote.isHidden = true
        compactMusicNote.translatesAutoresizingMaskIntoConstraints = false

        let compactRow = NSStackView(views: [compactDot, compactClockLabel, compactMusicNote])
        compactRow.orientation = .horizontal
        compactRow.alignment = .centerY
        compactRow.spacing = 8
        compactRow.translatesAutoresizingMaskIntoConstraints = false
        compactContainer.addSubview(compactRow)

        compactProgressTrack.wantsLayer = true
        compactProgressTrack.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
        compactProgressTrack.layer?.cornerRadius = 1.25
        compactProgressTrack.translatesAutoresizingMaskIntoConstraints = false
        compactContainer.addSubview(compactProgressTrack)

        compactProgressFill.wantsLayer = true
        compactProgressFill.layer?.backgroundColor = Theme.accentFocus.cgColor
        compactProgressFill.layer?.cornerRadius = 1.25
        compactProgressFill.translatesAutoresizingMaskIntoConstraints = false
        compactProgressTrack.addSubview(compactProgressFill)

        let cpWidth = compactProgressFill.widthAnchor.constraint(equalToConstant: 0)
        compactProgressWidth = cpWidth

        NSLayoutConstraint.activate([
            compactDot.widthAnchor.constraint(equalToConstant: 6),
            compactDot.heightAnchor.constraint(equalToConstant: 6),

            compactRow.centerXAnchor.constraint(equalTo: compactContainer.centerXAnchor),
            compactRow.centerYAnchor.constraint(equalTo: compactContainer.centerYAnchor, constant: -3),

            compactProgressTrack.leadingAnchor.constraint(equalTo: compactContainer.leadingAnchor, constant: 14),
            compactProgressTrack.trailingAnchor.constraint(equalTo: compactContainer.trailingAnchor, constant: -14),
            compactProgressTrack.bottomAnchor.constraint(equalTo: compactContainer.bottomAnchor, constant: -8),
            compactProgressTrack.heightAnchor.constraint(equalToConstant: 2.5),

            compactProgressFill.leadingAnchor.constraint(equalTo: compactProgressTrack.leadingAnchor),
            compactProgressFill.topAnchor.constraint(equalTo: compactProgressTrack.topAnchor),
            compactProgressFill.bottomAnchor.constraint(equalTo: compactProgressTrack.bottomAnchor),
            cpWidth,
        ])

        // Expanded Full Controls UI
        let host = expandedContainer

        // Phase pills
        focusPill.activeFill = Theme.accentFocus.withAlphaComponent(0.20)
        focusPill.activeText = Theme.accentFocus
        shortPill.activeFill = Theme.accentBreak.withAlphaComponent(0.20)
        shortPill.activeText = Theme.accentBreak
        longPill.activeFill = Theme.accentBreak.withAlphaComponent(0.20)
        longPill.activeText = Theme.accentBreak

        focusPill.target = self
        focusPill.action = #selector(tapFocus)
        shortPill.target = self
        shortPill.action = #selector(tapShort)
        longPill.target = self
        longPill.action = #selector(tapLong)

        for p in [focusPill, shortPill, longPill] {
            p.translatesAutoresizingMaskIntoConstraints = false
            p.layer?.cornerRadius = 6
            host.addSubview(p)
        }

        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
        countLabel.textColor = Theme.textMuted
        countLabel.alignment = .right
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(countLabel)

        settingsBtn.target = self
        settingsBtn.action = #selector(tapSettings)
        settingsBtn.contentTintColor = Theme.textSecondary
        settingsBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(settingsBtn)

        // Countdown & actions
        timerLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 30, weight: .semibold)
        timerLabel.textColor = Theme.textPrimary
        timerLabel.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(timerLabel)

        startBtn.isSelectedPill = true
        startBtn.layer?.cornerRadius = 13
        startBtn.target = self
        startBtn.action = #selector(tapStartPause)
        startBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(startBtn)

        resetBtn.target = self
        resetBtn.action = #selector(tapReset)
        resetBtn.contentTintColor = Theme.textSecondary
        resetBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(resetBtn)

        skipBtn.target = self
        skipBtn.action = #selector(tapSkip)
        skipBtn.contentTintColor = Theme.textSecondary
        skipBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(skipBtn)

        // Progress hairline
        progressTrack.wantsLayer = true
        progressTrack.layer?.backgroundColor = NSColor(white: 1.0, alpha: 0.12).cgColor
        progressTrack.layer?.cornerRadius = 1.5
        progressTrack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(progressTrack)

        progressFill.wantsLayer = true
        progressFill.layer?.backgroundColor = Theme.accentFocus.cgColor
        progressFill.layer?.cornerRadius = 1.5
        progressFill.translatesAutoresizingMaskIntoConstraints = false
        progressTrack.addSubview(progressFill)

        divider.wantsLayer = true
        divider.layer?.backgroundColor = Theme.hairline.cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(divider)

        // Music header
        trackBtn.isBordered = false
        trackBtn.alignment = .left
        trackBtn.lineBreakMode = .byTruncatingTail
        trackBtn.target = self
        trackBtn.action = #selector(tapPlaylist)
        trackBtn.toolTip = L10n.t("tip.track")
        trackBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(trackBtn)

        timeLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular)
        timeLabel.textColor = Theme.textMuted
        timeLabel.alignment = .right
        timeLabel.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(timeLabel)

        importBtn.target = self
        importBtn.action = #selector(tapImport)
        importBtn.contentTintColor = Theme.textSecondary
        importBtn.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(importBtn)

        // Seek bar
        seekBar.fillColor = Theme.accentFocus
        seekBar.onSeek = { [weak self] ratio, finished in
            self?.onSeekMusic?(ratio, finished)
        }
        seekBar.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(seekBar)

        // Music transport
        for b in [prevBtn, playMusicBtn, nextBtn, modeBtn] {
            b.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(b)
        }
        prevBtn.target = self
        prevBtn.action = #selector(tapPrev)
        playMusicBtn.target = self
        playMusicBtn.action = #selector(tapPlayMusic)
        nextBtn.target = self
        nextBtn.action = #selector(tapNext)
        modeBtn.target = self
        modeBtn.action = #selector(tapCycleMode)
        modeBtn.contentTintColor = Theme.textSecondary

        let volCfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .regular)
        volIcon.image = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: L10n.t("tip.volume"))?.withSymbolConfiguration(volCfg)
        volIcon.contentTintColor = Theme.textMuted
        volIcon.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(volIcon)

        volBar.value = 0.72
        volBar.fillColor = NSColor(white: 1.0, alpha: 0.65)
        volBar.onSeek = { [weak self] ratio, _ in
            self?.onVolumeChange?(Float(ratio))
        }
        volBar.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(volBar)

        let pfWidth = progressFill.widthAnchor.constraint(equalToConstant: 0)
        progressFillWidth = pfWidth

        NSLayoutConstraint.activate([
            // Row 1: Phase pills + count + settings
            focusPill.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 12),
            focusPill.topAnchor.constraint(equalTo: host.topAnchor, constant: 10),
            focusPill.widthAnchor.constraint(equalToConstant: 40),
            focusPill.heightAnchor.constraint(equalToConstant: 20),

            shortPill.leadingAnchor.constraint(equalTo: focusPill.trailingAnchor, constant: 4),
            shortPill.centerYAnchor.constraint(equalTo: focusPill.centerYAnchor),
            shortPill.widthAnchor.constraint(equalToConstant: 40),
            shortPill.heightAnchor.constraint(equalToConstant: 20),

            longPill.leadingAnchor.constraint(equalTo: shortPill.trailingAnchor, constant: 4),
            longPill.centerYAnchor.constraint(equalTo: focusPill.centerYAnchor),
            longPill.widthAnchor.constraint(equalToConstant: 40),
            longPill.heightAnchor.constraint(equalToConstant: 20),

            settingsBtn.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -10),
            settingsBtn.centerYAnchor.constraint(equalTo: focusPill.centerYAnchor),
            settingsBtn.widthAnchor.constraint(equalToConstant: 22),
            settingsBtn.heightAnchor.constraint(equalToConstant: 22),

            countLabel.trailingAnchor.constraint(equalTo: settingsBtn.leadingAnchor, constant: -6),
            countLabel.centerYAnchor.constraint(equalTo: focusPill.centerYAnchor),

            // Row 2: Countdown + Start/Reset/Skip
            timerLabel.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14),
            timerLabel.topAnchor.constraint(equalTo: focusPill.bottomAnchor, constant: 4),

            skipBtn.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -10),
            skipBtn.centerYAnchor.constraint(equalTo: timerLabel.centerYAnchor),
            skipBtn.widthAnchor.constraint(equalToConstant: 24),
            skipBtn.heightAnchor.constraint(equalToConstant: 24),

            resetBtn.trailingAnchor.constraint(equalTo: skipBtn.leadingAnchor, constant: -3),
            resetBtn.centerYAnchor.constraint(equalTo: timerLabel.centerYAnchor),
            resetBtn.widthAnchor.constraint(equalToConstant: 24),
            resetBtn.heightAnchor.constraint(equalToConstant: 24),

            startBtn.trailingAnchor.constraint(equalTo: resetBtn.leadingAnchor, constant: -6),
            startBtn.centerYAnchor.constraint(equalTo: timerLabel.centerYAnchor),
            startBtn.widthAnchor.constraint(equalToConstant: 74),
            startBtn.heightAnchor.constraint(equalToConstant: 26),

            // Progress track
            progressTrack.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14),
            progressTrack.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -14),
            progressTrack.topAnchor.constraint(equalTo: timerLabel.bottomAnchor, constant: 7),
            progressTrack.heightAnchor.constraint(equalToConstant: 3),

            progressFill.leadingAnchor.constraint(equalTo: progressTrack.leadingAnchor),
            progressFill.topAnchor.constraint(equalTo: progressTrack.topAnchor),
            progressFill.bottomAnchor.constraint(equalTo: progressTrack.bottomAnchor),
            pfWidth,

            // Divider
            divider.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 12),
            divider.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -12),
            divider.topAnchor.constraint(equalTo: progressTrack.bottomAnchor, constant: 10),
            divider.heightAnchor.constraint(equalToConstant: 1),

            // Music Row 1: Title + Time + Import
            importBtn.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -10),
            importBtn.topAnchor.constraint(equalTo: divider.bottomAnchor, constant: 8),
            importBtn.widthAnchor.constraint(equalToConstant: 26),
            importBtn.heightAnchor.constraint(equalToConstant: 22),

            timeLabel.trailingAnchor.constraint(equalTo: importBtn.leadingAnchor, constant: -6),
            timeLabel.centerYAnchor.constraint(equalTo: importBtn.centerYAnchor),

            trackBtn.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14),
            trackBtn.trailingAnchor.constraint(lessThanOrEqualTo: timeLabel.leadingAnchor, constant: -8),
            trackBtn.centerYAnchor.constraint(equalTo: importBtn.centerYAnchor),
            trackBtn.heightAnchor.constraint(equalToConstant: 20),

            // Music Row 2: Seek bar
            seekBar.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14),
            seekBar.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -14),
            seekBar.topAnchor.constraint(equalTo: importBtn.bottomAnchor, constant: 5),
            seekBar.heightAnchor.constraint(equalToConstant: 12),

            // Music Row 3: Transport + Volume
            prevBtn.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 10),
            prevBtn.topAnchor.constraint(equalTo: seekBar.bottomAnchor, constant: 4),
            prevBtn.widthAnchor.constraint(equalToConstant: 24),
            prevBtn.heightAnchor.constraint(equalToConstant: 22),

            playMusicBtn.leadingAnchor.constraint(equalTo: prevBtn.trailingAnchor, constant: 2),
            playMusicBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            playMusicBtn.widthAnchor.constraint(equalToConstant: 26),
            playMusicBtn.heightAnchor.constraint(equalToConstant: 22),

            nextBtn.leadingAnchor.constraint(equalTo: playMusicBtn.trailingAnchor, constant: 2),
            nextBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            nextBtn.widthAnchor.constraint(equalToConstant: 24),
            nextBtn.heightAnchor.constraint(equalToConstant: 22),

            modeBtn.leadingAnchor.constraint(equalTo: nextBtn.trailingAnchor, constant: 6),
            modeBtn.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            modeBtn.widthAnchor.constraint(equalToConstant: 24),
            modeBtn.heightAnchor.constraint(equalToConstant: 22),

            volBar.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -14),
            volBar.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            volBar.widthAnchor.constraint(equalToConstant: 64),
            volBar.heightAnchor.constraint(equalToConstant: 12),

            volIcon.trailingAnchor.constraint(equalTo: volBar.leadingAnchor, constant: -6),
            volIcon.centerYAnchor.constraint(equalTo: prevBtn.centerYAnchor),
            volIcon.widthAnchor.constraint(equalToConstant: 14),
            volIcon.heightAnchor.constraint(equalToConstant: 14),
        ])
    }

    /// Re-applies the fixed labels after a language change (the rest is refreshed every tick).
    func applyStrings() {
        for (pill, key) in [(focusPill, "card.focus"), (shortPill, "card.short"), (longPill, "card.long")] {
            pill.title = L10n.t(key)
            pill.updateAppearance()
        }
        settingsBtn.toolTip = L10n.t("tip.settings")
        resetBtn.toolTip = L10n.t("tip.reset")
        skipBtn.toolTip = L10n.t("tip.skip")
        importBtn.toolTip = L10n.t("tip.import")
        prevBtn.toolTip = L10n.t("tip.prev")
        playMusicBtn.toolTip = L10n.t("tip.play")
        nextBtn.toolTip = L10n.t("tip.next")
        trackBtn.toolTip = L10n.t("tip.track")
    }

    func updateTimer(phase: PomodoroPhase, status: PomodoroStatus, clockText: String, progress: Double, completed: Int) {
        let isBreak = phase != .focus
        let clamped = min(1, max(0, progress))
        focusPill.isSelectedPill = (phase == .focus)
        shortPill.isSelectedPill = (phase == .shortBreak)
        longPill.isSelectedPill = (phase == .longBreak)

        countLabel.stringValue = L10n.plural(completed, "card.round", "card.rounds")
        timerLabel.stringValue = clockText
        compactClockLabel.stringValue = clockText

        switch status {
        case .running:
            compactDot.layer?.backgroundColor = (isBreak ? Theme.accentBreak : Theme.accentFocus).cgColor
        case .paused, .finished:
            compactDot.layer?.backgroundColor = Theme.attention.cgColor
        case .idle:
            compactDot.layer?.backgroundColor = Theme.dotIdle.cgColor
        }

        startBtn.activeFill = isBreak ? Theme.accentBreakFill : Theme.accentFocusFill
        switch status {
        case .running:
            startBtn.title = L10n.t("card.pause")
        case .paused:
            startBtn.title = L10n.t("card.resume")
        case .finished:
            startBtn.title = L10n.t(phase == .focus ? "card.start_break" : "card.start_focus")
        case .idle:
            startBtn.title = L10n.t(isBreak ? "card.start_break" : "card.start_focus")
        }
        startBtn.updateAppearance()

        let barColor = (isBreak ? Theme.accentBreak : Theme.accentFocus).cgColor
        progressFill.layer?.backgroundColor = barColor
        compactProgressFill.layer?.backgroundColor = barColor

        let expandedTrackW = max(0, progressTrack.bounds.width > 0 ? progressTrack.bounds.width : 324)
        progressFillWidth?.constant = expandedTrackW * CGFloat(clamped)

        let compactTrackW = max(0, compactProgressTrack.bounds.width > 0 ? compactProgressTrack.bounds.width : 148)
        compactProgressWidth?.constant = compactTrackW * CGFloat(clamped)
    }

    func updateMusic(title: String, currentTime: String, durationTime: String, ratio: Double, isPlaying: Bool, playMode: PlayMode, volume: Float, trackCount: Int) {
        compactMusicNote.isHidden = !isPlaying
        let displayTitle = trackCount > 0 ? "♪  \(title)" : L10n.t("card.import_hint")
        let color = trackCount > 0 ? Theme.textPrimary : Theme.textMuted
        trackBtn.attributedTitle = NSAttributedString(
            string: displayTitle,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: color,
            ]
        )
        timeLabel.stringValue = "\(currentTime) / \(durationTime)"
        seekBar.value = ratio
        playMusicBtn.setSymbol(isPlaying ? "pause.fill" : "play.fill", pointSize: 13)
        switch playMode {
        case .list:
            modeBtn.setSymbol("repeat", pointSize: 11)
            modeBtn.toolTip = L10n.t("mode.list")
        case .single:
            modeBtn.setSymbol("repeat.1", pointSize: 11)
            modeBtn.toolTip = L10n.t("mode.single")
        case .shuffle:
            modeBtn.setSymbol("shuffle", pointSize: 11)
            modeBtn.toolTip = L10n.t("mode.shuffle")
        }
        volBar.value = Double(volume)
    }

    @objc private func tapFocus() { onPhaseSelect?(.focus) }
    @objc private func tapShort() { onPhaseSelect?(.shortBreak) }
    @objc private func tapLong() { onPhaseSelect?(.longBreak) }
    @objc private func tapStartPause() { onStartPause?() }
    @objc private func tapReset() { onReset?() }
    @objc private func tapSkip() { onSkip?() }
    @objc private func tapSettings() { onSettingsMenu?(settingsBtn) }
    @objc private func tapImport() { onPickMusic?() }
    @objc private func tapPlaylist() { onShowPlaylist?(trackBtn) }
    @objc private func tapPlayMusic() { onPlayPauseMusic?() }
    @objc private func tapPrev() { onPrevTrack?() }
    @objc private func tapNext() { onNextTrack?() }
    @objc private func tapCycleMode() { onCyclePlayMode?() }
}

// MARK: - Bubble & Stage Views

final class PetBubbleView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        applyStyle(.normal)

        label.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        label.textColor = NSColor.white
        label.alignment = .center
        label.maximumNumberOfLines = 4
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func applyStyle(_ style: BubbleStyle) {
        switch style {
        case .normal:
            layer?.backgroundColor = NSColor(calibratedRed: 0.12, green: 0.15, blue: 0.22, alpha: 0.88).cgColor
            layer?.borderColor = NSColor(calibratedRed: 0.45, green: 0.72, blue: 0.96, alpha: 0.55).cgColor
            layer?.borderWidth = 1
        case .attention:
            layer?.backgroundColor = NSColor(calibratedRed: 0.24, green: 0.17, blue: 0.09, alpha: 0.94).cgColor
            layer?.borderColor = NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.24, alpha: 0.95).cgColor
            layer?.borderWidth = 1.5
        case .error:
            layer?.backgroundColor = NSColor(calibratedRed: 0.24, green: 0.10, blue: 0.12, alpha: 0.94).cgColor
            layer?.borderColor = NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.40, alpha: 0.95).cgColor
            layer?.borderWidth = 1.5
        case .done:
            layer?.backgroundColor = NSColor(calibratedRed: 0.10, green: 0.20, blue: 0.15, alpha: 0.92).cgColor
            layer?.borderColor = NSColor(calibratedRed: 0.35, green: 0.84, blue: 0.58, alpha: 0.90).cgColor
            layer?.borderWidth = 1.3
        }
        layer?.cornerRadius = 11
    }

    func setText(_ text: String, visible: Bool, originX: CGFloat = 6, baseY: CGFloat, width: CGFloat, style: BubbleStyle = .normal) {
        label.stringValue = text
        applyStyle(style)
        let shouldShow = visible && !text.isEmpty
        isHidden = !shouldShow
        if shouldShow {
            let fitSize = label.sizeThatFits(NSSize(width: max(40, width - 20), height: 120))
            let height = max(28, ceil(fitSize.height) + 12)
            frame = NSRect(x: originX, y: baseY, width: width, height: height)
        }
    }
}

final class PetWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

final class PassthroughContainerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        for subview in subviews.reversed() {
            if subview.isHidden || subview.alphaValue <= 0.01 { continue }
            if let hit = subview.hitTest(point) {
                return hit
            }
        }
        return nil
    }
}

struct SpriteAlphaMask {
    let width: Int
    let height: Int
    let imageAspect: CGFloat
    private let alpha: [UInt8]

    init?(image: NSImage, maxDim: Int = 200) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width > 0, cg.height > 0 else {
            return nil
        }
        let scale = min(1.0, Double(maxDim) / Double(max(cg.width, cg.height)))
        let w = max(1, Int(round(Double(cg.width) * scale)))
        let h = max(1, Int(round(Double(cg.height) * scale)))
        var buf = [UInt8](repeating: 0, count: w * h)
        let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
                  ) else {
                return false
            }
            ctx.interpolationQuality = .low
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        self.width = w
        self.height = h
        self.imageAspect = CGFloat(cg.width) / CGFloat(cg.height)
        self.alpha = buf
    }

    func isOpaque(at localPoint: NSPoint, in bounds: NSRect) -> Bool {
        guard bounds.width > 0, bounds.height > 0 else { return false }
        let boundsAspect = bounds.width / bounds.height
        let drawRect: NSRect
        if imageAspect > boundsAspect {
            let drawH = bounds.width / imageAspect
            drawRect = NSRect(x: bounds.minX, y: bounds.minY + (bounds.height - drawH) / 2, width: bounds.width, height: drawH)
        } else {
            let drawW = bounds.height * imageAspect
            drawRect = NSRect(x: bounds.minX + (bounds.width - drawW) / 2, y: bounds.minY, width: drawW, height: bounds.height)
        }
        guard drawRect.contains(localPoint) else { return false }
        let nx = (localPoint.x - drawRect.minX) / drawRect.width
        let ny = (localPoint.y - drawRect.minY) / drawRect.height
        let px = min(width - 1, max(0, Int(nx * CGFloat(width))))
        let py = min(height - 1, max(0, Int((1.0 - ny) * CGFloat(height))))
        return alpha[py * width + px] >= 20
    }
}

final class PetStageView: NSImageView {
    var onPoke: (() -> Void)?
    var contextMenuProvider: (() -> NSMenu)?
    var currentMask: SpriteAlphaMask?
    private var dragStartScreenPoint: NSPoint?
    private var windowStartOrigin: NSPoint?
    private var didDrag = false
    private(set) var isDraggingWindow = false

    func isOpaqueAtWindowPoint(_ winPoint: NSPoint) -> Bool {
        let local = convert(winPoint, from: nil)
        guard bounds.contains(local) else { return false }
        if let mask = currentMask {
            return mask.isOpaque(at: local, in: bounds)
        }
        return true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        if let mask = currentMask, !mask.isOpaque(at: local, in: bounds) {
            return nil
        }
        return super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        windowStartOrigin = window?.frame.origin
        didDrag = false
        isDraggingWindow = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let startScreen = dragStartScreenPoint,
              let startOrigin = windowStartOrigin,
              let win = window else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - startScreen.x
        let dy = current.y - startScreen.y
        if hypot(dx, dy) > 4 {
            didDrag = true
            win.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
        }
    }

    override func mouseUp(with event: NSEvent) {
        if !didDrag {
            onPoke?()
        }
        dragStartScreenPoint = nil
        windowStartOrigin = nil
        didDrag = false
        isDraggingWindow = false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        return contextMenuProvider?()
    }
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate, AVAudioPlayerDelegate {
    private var window: PetWindow!
    private var containerView: NSView!
    private var imageView: PetStageView!
    private var bubbleView: PetBubbleView!
    private var agentBoxView: AgentStatusBoxView!
    private var pomodoroCardView: PomodoroCardView!
    private var statusItem: NSStatusItem!

    private var sprites: [PetPose: NSImage] = [:]
    private var spriteMasks: [PetPose: SpriteAlphaMask] = [:]
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var manualMode: PetMode = .auto
    private var showBubble: Bool = true
    private var clickThrough: Bool = false
    private var petSize: CGFloat = 180

    private var typingTick: Int = 0
    private var pokeUntil: Date?
    private var pokePose: PetPose = .exclaim
    private var pokeText: String = ""
    private var noticeWorkItems: [DispatchWorkItem] = []

    // Coding agents (see Agents.swift)
    private lazy var agentMonitor = AgentMonitor(agentsDir: agentsDir)

    // Pomodoro state
    private var config = PomodoroConfig()
    private var pomoPhase: PomodoroPhase = .focus
    private var pomoStatus: PomodoroStatus = .idle
    private var pomoRemainingSec: TimeInterval = 25 * 60
    private var pomoEndDate: Date?
    private var isCardExpanded: Bool = false
    private var isMenuOpen: Bool = false
    private var collapseWorkItem: DispatchWorkItem?
    private var lastActiveAgentCount: Int = 0

    // Focus guard (专注防摸鱼, see FocusGuard.swift) + pomodoro state that survives restarts
    private var focusGuard: FocusGuard!
    private var pendingFocusTask: String?
    private var autoStartWork: DispatchWorkItem?
    private var nextFocusAutoStarted = false
    private var pausedAt: Date?
    private var pauseLimitWork: DispatchWorkItem?
    private var restoredFocusTask = ""
    private var pokeStyle: BubbleStyle = .normal

    // Music player state
    private var audioPlayer: AVAudioPlayer?
    private var tracks: [AudioTrack] = []
    private var currentTrackIndex: Int = -1
    private var isScrubbingMusic = false

    private let dataDir = TetherPaths.dataDir
    private let customSpritesDir = TetherPaths.spritesDir
    private lazy var bundledSpritesDir = Bundle.main.resourcePath.map { "\($0)/sprites" } ?? ""
    private let agentsDir = TetherPaths.agentsDir
    private lazy var configPath = "\(dataDir)/pomodoro.json"
    private lazy var pomoStatePath = "\(dataDir)/pomodoro-state.json"
    private lazy var audioCacheDir = "\(dataDir)/audio-cache"

    private let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "flac", "aac", "aiff", "aif", "alac", "caf", "mp4", "ogg", "opus", "webm", "wma"]
    private let transcodeExtensions: Set<String> = ["ogg", "opus", "webm", "wma"]


    func applicationDidFinishLaunching(_ notification: Notification) {
        TetherPaths.ensureDataDirs()
        DispatchQueue.global(qos: .utility).async { _ = ToolLocator.loginPath }   // warm up off the main thread
        // No saved timer state yet = the very first launch.
        let firstLaunch = !FileManager.default.fileExists(atPath: pomoStatePath)
        loadConfig()
        pomoRemainingSec = TimeInterval(config.focusMinutes * 60)
        setupFocusGuard()
        if firstLaunch {
            manualMode = .pomodoro   // something to do right away, even with no coding agents around
        } else {
            restorePomoState()
        }
        loadSprites()
        setupWindow()
        setupMousePassthroughMonitors()
        setupStatusBar()
        setupEditMenu()
        updateLayout(keepRightBottom: false)
        if !config.musicDir.isEmpty {
            loadTracksFromDirectory(URL(fileURLWithPath: config.musicDir), autoPlay: false)
        }
        updateFrame()
        updatePomodoroAndMusicUI()
        syncFocusGuard()
        syncPauseLimit(announce: false)

        if firstLaunch {
            savePomoState()
            showNoticeSequence([
                (L10n.t("welcome.1"), .exclaim, 5),
                (L10n.t("welcome.2"), .question, 6),
            ], style: .done, initialDelay: 0.8)
        } else if let problem = focusGuard.settingsError {
            showNotice(problem, pose: .backspace, duration: 7, style: .error)
        }

        Timer.scheduledTimer(withTimeInterval: 0.22, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    // MARK: - Persistence

    private func loadConfig() {
        guard let data = FileManager.default.contents(atPath: configPath),
              let decoded = try? JSONDecoder().decode(PomodoroConfig.self, from: data) else {
            return
        }
        config = decoded
        L10n.preference = config.language
        petSize = CGFloat(min(320, max(80, config.petSize)))
        showBubble = config.showBubble
        clickThrough = config.clickThrough
    }

    private func saveConfig() {
        let dir = (configPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: URL(fileURLWithPath: configPath), options: .atomic)
        }
    }

    // MARK: - Setup

    private func resolveSpritePath(_ filename: String) -> (path: String, isCustom: Bool)? {
        let custom = "\(customSpritesDir)/\(filename)"
        if FileManager.default.fileExists(atPath: custom) {
            return (custom, true)
        }
        if !bundledSpritesDir.isEmpty {
            let bundled = "\(bundledSpritesDir)/\(filename)"
            if FileManager.default.fileExists(atPath: bundled) {
                return (bundled, false)
            }
        }
        return nil
    }

    private func loadSprites() {
        L10n.loadOverrides(from: "\(customSpritesDir)/lines.json")
        sprites.removeAll()
        spriteMasks.removeAll()
        let mapping: [(PetPose, String)] = [
            (.idle, "idle.png"),
            (.left, "left.png"),
            (.right, "right.png"),
            (.backspace, "backspace.png"),
            (.exclaim, "exclaim.png"),
            (.question, "question.png"),
        ]
        for (pose, filename) in mapping {
            if let resolved = resolveSpritePath(filename),
               let img = NSImage(contentsOfFile: resolved.path) {
                sprites[pose] = img
                if let mask = SpriteAlphaMask(image: img) {
                    spriteMasks[pose] = mask
                }
            }
        }
    }

    private func setPetPose(_ pose: PetPose) {
        imageView.image = sprites[pose] ?? sprites[.idle]
        imageView.currentMask = spriteMasks[pose] ?? spriteMasks[.idle]
    }

    private func setupMousePassthroughMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .flagsChanged]) { [weak self] _ in
            self?.updateMousePassthrough()
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .flagsChanged, .leftMouseUp]) { [weak self] event in
            self?.updateMousePassthrough()
            return event
        }
    }

    private func updateMousePassthrough() {
        guard window != nil else { return }

        // Keep interaction active while dragging, scrubbing, or showing a popup menu
        if imageView.isDraggingWindow || pomodoroCardView.isDraggingWindow || isScrubbingMusic || isMenuOpen {
            if window.ignoresMouseEvents { window.ignoresMouseEvents = false }
            return
        }

        let screenPt = NSEvent.mouseLocation
        let optionHeld = NSEvent.modifierFlags.contains(.option)

        guard window.frame.contains(screenPt) else {
            if manualMode == .pomodoro && isCardExpanded && collapseWorkItem == nil {
                handleCardHover(inside: false)
            }
            if !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
            return
        }

        let winPt = window.convertPoint(fromScreen: screenPt)

        // Pomodoro card stays interactive even in click-through mode so timer & music remain accessible
        let overCard = !pomodoroCardView.isHidden && pomodoroCardView.alphaValue > 0.05 && pomodoroCardView.frame.contains(winPt)
        if overCard {
            if window.ignoresMouseEvents { window.ignoresMouseEvents = false }
            if manualMode == .pomodoro && !isCardExpanded {
                handleCardHover(inside: true)
            }
            return
        }

        if manualMode == .pomodoro && isCardExpanded && collapseWorkItem == nil {
            handleCardHover(inside: false)
        }

        // In click-through mode, everything except the pomodoro card passes through unless Option is held
        if clickThrough && !optionHeld {
            if !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
            return
        }

        // Normal mode (or click-through + Option): only opaque pixels of the pet and visible overlays catch clicks
        let overAgentBox = !agentBoxView.isHidden && agentBoxView.alphaValue > 0.05 && agentBoxView.frame.contains(winPt)
        let overBubble = !bubbleView.isHidden && bubbleView.alphaValue > 0.05 && bubbleView.frame.contains(winPt)
        let overPetOpaque = !imageView.isHidden && imageView.isOpaqueAtWindowPoint(winPt)

        let shouldIgnore = !(overAgentBox || overBubble || overPetOpaque)
        if window.ignoresMouseEvents != shouldIgnore {
            window.ignoresMouseEvents = shouldIgnore
        }
    }

    private func setupWindow() {
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let winWidth = petSize + 60
        let winHeight = petSize + 88
        var originX = screenFrame.maxX - winWidth - 28
        var originY = screenFrame.minY + 32
        // Back where it was last time, if that spot is still on a screen.
        if let x = config.windowX, let y = config.windowY,
           NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -20, dy: -20).contains(NSPoint(x: x + 40, y: y + 40)) }) {
            originX = CGFloat(x)
            originY = CGFloat(y)
        }

        window = PetWindow(
            contentRect: NSRect(x: originX, y: originY, width: winWidth, height: winHeight),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = false
        window.ignoresMouseEvents = true

        containerView = PassthroughContainerView(frame: NSRect(x: 0, y: 0, width: winWidth, height: winHeight))
        containerView.autoresizingMask = [.width, .height]

        bubbleView = PetBubbleView(frame: NSRect(x: 6, y: petSize + 6, width: winWidth - 12, height: 28))
        containerView.addSubview(bubbleView)

        imageView = PetStageView(frame: NSRect(x: 30, y: 4, width: petSize, height: petSize))
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.onPoke = { [weak self] in
            self?.handlePetClicked()
        }
        imageView.contextMenuProvider = { [weak self] in
            self?.buildMenu() ?? NSMenu()
        }
        containerView.addSubview(imageView)

        agentBoxView = AgentStatusBoxView(frame: .zero)
        agentBoxView.isHidden = true
        agentBoxView.onDismissClick = { [weak self] in
            self?.dismissActiveAlerts()
        }
        containerView.addSubview(agentBoxView)

        pomodoroCardView = PomodoroCardView(frame: .zero)
        pomodoroCardView.isHidden = true
        wirePomodoroCardCallbacks()
        containerView.addSubview(pomodoroCardView)

        window.contentView = containerView
        window.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
            self?.scheduleSaveWindowPosition()
        }
    }

    private var savePositionWork: DispatchWorkItem?

    private func scheduleSaveWindowPosition() {
        savePositionWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, let win = self.window else { return }
            self.config.windowX = Double(win.frame.origin.x)
            self.config.windowY = Double(win.frame.origin.y)
            self.saveConfig()
        }
        savePositionWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func wirePomodoroCardCallbacks() {
        pomodoroCardView.onPhaseSelect = { [weak self] phase in
            self?.switchPhase(phase, autoStart: false)
        }
        pomodoroCardView.onStartPause = { [weak self] in
            self?.togglePomodoroStartPause()
        }
        pomodoroCardView.onReset = { [weak self] in
            self?.resetPomodoro()
        }
        pomodoroCardView.onSkip = { [weak self] in
            self?.skipPomodoroPhase()
        }
        pomodoroCardView.onSettingsMenu = { [weak self] anchor in
            self?.showPomodoroSettingsMenu(relativeTo: anchor)
        }
        pomodoroCardView.onPickMusic = { [weak self] in
            self?.openMusicPicker()
        }
        pomodoroCardView.onDropURLs = { [weak self] urls in
            self?.importMusicURLs(urls)
        }
        pomodoroCardView.onShowPlaylist = { [weak self] anchor in
            self?.showPlaylistMenu(relativeTo: anchor)
        }
        pomodoroCardView.onPlayPauseMusic = { [weak self] in
            self?.toggleMusicPlayPause()
        }
        pomodoroCardView.onPrevTrack = { [weak self] in
            self?.playAdjacentTrack(step: -1)
        }
        pomodoroCardView.onNextTrack = { [weak self] in
            self?.playAdjacentTrack(step: 1)
        }
        pomodoroCardView.onCyclePlayMode = { [weak self] in
            self?.cyclePlayMode()
        }
        pomodoroCardView.onSeekMusic = { [weak self] ratio, finished in
            guard let self = self, let player = self.audioPlayer, player.duration > 0 else { return }
            self.isScrubbingMusic = !finished
            player.currentTime = ratio * player.duration
            self.updatePomodoroAndMusicUI()
        }
        pomodoroCardView.onVolumeChange = { [weak self] vol in
            guard let self = self else { return }
            self.config.volume = vol
            self.audioPlayer?.volume = vol
            self.saveConfig()
        }
        pomodoroCardView.onHoverChanged = { [weak self] inside in
            self?.handleCardHover(inside: inside)
        }
    }

    private func handleCardHover(inside: Bool) {
        guard manualMode == .pomodoro else { return }
        collapseWorkItem?.cancel()
        collapseWorkItem = nil

        if inside {
            if !isCardExpanded {
                isCardExpanded = true
                updatePomodoroSubframes(animated: true)
            }
        } else {
            if isMenuOpen || isScrubbingMusic { return }
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, self.manualMode == .pomodoro else { return }
                if self.isMenuOpen || self.isScrubbingMusic { return }
                let mouseLoc = NSEvent.mouseLocation
                let cardScreenRect = self.window.convertToScreen(self.pomodoroCardView.frame)
                if !cardScreenRect.insetBy(dx: -8, dy: -8).contains(mouseLoc) {
                    self.isCardExpanded = false
                    self.updatePomodoroSubframes(animated: true)
                }
            }
            collapseWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.30, execute: item)
        }
    }

    private func updatePomodoroSubframes(animated: Bool) {
        guard manualMode == .pomodoro else { return }
        let winW = window.frame.width
        let cardW = isCardExpanded ? (winW - 12) : max(172, petSize - 4)
        let cardH: CGFloat = isCardExpanded ? 168 : 56
        let cardFrame = NSRect(x: isCardExpanded ? 6 : 8, y: 6, width: cardW, height: cardH)

        let petY = cardH + 12
        let petFrame = NSRect(x: 8, y: petY, width: petSize, height: petSize)

        let activeCount = lastActiveAgentCount
        let showAgentBox = activeCount > 0
        let boxX = petFrame.maxX + 8
        let boxW = max(152, winW - boxX - 6)
        let boxH = agentBoxView.requiredHeight(for: activeCount)
        let boxY = petY + max(4, (petSize - boxH) / 2 - 4)
        let boxFrame = NSRect(x: boxX, y: boxY, width: boxW, height: max(40, boxH))

        pomodoroCardView.setExpanded(isCardExpanded, animated: animated)

        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.pomodoroCardView.animator().frame = cardFrame
                self.imageView.animator().frame = petFrame
                if showAgentBox {
                    self.agentBoxView.isHidden = false
                    self.agentBoxView.animator().frame = boxFrame
                    self.agentBoxView.animator().alphaValue = 1
                } else {
                    self.agentBoxView.animator().alphaValue = 0
                }
            } completionHandler: {
                if !showAgentBox {
                    self.agentBoxView.isHidden = true
                }
            }
        } else {
            pomodoroCardView.frame = cardFrame
            imageView.frame = petFrame
            agentBoxView.frame = boxFrame
            agentBoxView.alphaValue = showAgentBox ? 1 : 0
            agentBoxView.isHidden = !showAgentBox
        }
    }

    private func updateLayout(keepRightBottom: Bool = true) {
        let oldFrame = window.frame
        let isPomo = (manualMode == .pomodoro)

        let newW: CGFloat
        let newH: CGFloat

        if isPomo {
            let cardW: CGFloat = max(352, petSize + 178)
            let cardH: CGFloat = 168
            let gap: CGFloat = 8
            let topPad: CGFloat = 62
            newW = cardW + 12
            newH = cardH + gap + petSize + topPad
        } else {
            newW = petSize + 60
            newH = petSize + 88
        }

        var originX = oldFrame.origin.x
        let originY = oldFrame.origin.y
        if keepRightBottom {
            originX = oldFrame.maxX - newW
            if let screen = window.screen ?? NSScreen.main {
                let vf = screen.visibleFrame
                originX = min(max(vf.minX + 8, originX), vf.maxX - newW - 8)
            }
        }

        window.setFrame(NSRect(x: originX, y: originY, width: newW, height: newH), display: true, animate: false)

        if isPomo {
            pomodoroCardView.isHidden = false
            updatePomodoroSubframes(animated: false)
        } else {
            isCardExpanded = false
            pomodoroCardView.isHidden = true
            agentBoxView.isHidden = true
            imageView.frame = NSRect(x: 30, y: 4, width: petSize, height: petSize)
        }
    }

    // MARK: - Status Bar & Menus

    /// Menu-bar-only apps have no Edit menu, and macOS routes ⌘V/⌘C/⌘X/⌘A to text fields through it.
    /// This menu is never shown; it only makes those shortcuts work in the dialogs.
    private func setupEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        main.addItem(appItem)
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusBarIcon()
        statusItem.button?.toolTip = "Tether"
        rebuildMenu()
    }

    private func updateStatusBarIcon() {
        if let resolved = resolveSpritePath("menubar.png"),
           let icon = NSImage(contentsOfFile: resolved.path) {
            icon.size = NSSize(width: 18, height: 18)
            icon.isTemplate = !resolved.isCustom
            statusItem.button?.image = icon
            statusItem.button?.title = ""
        } else {
            statusItem.button?.image = nil
            statusItem.button?.title = "Tether"
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func item(_ key: String, _ action: Selector?, on: Bool? = nil, key equiv: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: L10n.t(key), action: action, keyEquivalent: equiv)
            if let on = on { i.state = on ? .on : .off }
            return i
        }
        func submenu(_ key: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let sub = NSMenu()
            items.forEach { sub.addItem($0) }
            let root = NSMenuItem(title: L10n.t(key), action: nil, keyEquivalent: "")
            root.submenu = sub
            return root
        }

        if manualMode == .pomodoro {
            let key: String
            switch pomoStatus {
            case .running: key = "menu.pause_timer"
            case .paused: key = "menu.resume_timer"
            case .idle, .finished: key = (pomoPhase == .focus) ? "menu.start_focus" : "menu.start_break"
            }
            menu.addItem(item(key, #selector(menuTogglePomodoro)))
            menu.addItem(NSMenuItem.separator())
        }

        for (key, mode) in [("menu.mode_agents", PetMode.auto), ("menu.mode_pomodoro", PetMode.pomodoro)] {
            let i = item(key, #selector(selectMode(_:)), on: manualMode == mode)
            i.representedObject = mode.rawValue
            menu.addItem(i)
        }

        menu.addItem(item("menu.import_music", #selector(menuImportMusic)))

        if let fg = focusGuard {
            var guardItems = [
                item("menu.guard_enabled", #selector(toggleFocusGuard), on: fg.settings.enabled),
                item("menu.ask_task", #selector(toggleAskFocusTask), on: fg.settings.askTaskOnStart),
            ]
            var judgeItems: [NSMenuItem] = []
            for (title, value) in [("OpenAI / DeepSeek / Ollama", "openai"), ("Claude CLI", "claude"), (L10n.t("menu.judge_off"), "off")] {
                let i = NSMenuItem(title: title, action: #selector(selectJudge(_:)), keyEquivalent: "")
                i.representedObject = value
                i.state = (fg.settings.judge == value || (value == "openai" && fg.settings.judge == "deepseek")) ? .on : .off
                judgeItems.append(i)
            }
            judgeItems.append(NSMenuItem.separator())
            judgeItems.append(item("menu.api_key", #selector(promptAPIKey)))
            guardItems.append(submenu("menu.judge", judgeItems))
            guardItems.append(item("menu.beeminder", #selector(promptBeeminder), on: fg.beeminder.isConfigured))
            if fg.isActive {
                guardItems.append(NSMenuItem.separator())
                let taskText = fg.task.isEmpty ? L10n.t("menu.current_round") : L10n.t("menu.task", ["task": fg.task])
                let slips = L10n.plural(fg.slips, "menu.slip", "menu.slips")
                guardItems.append(NSMenuItem(title: "\(taskText) · \(slips)", action: nil, keyEquivalent: ""))
            }
            guardItems.append(NSMenuItem.separator())
            guardItems.append(item("menu.edit_rules", #selector(openFocusGuardSettings)))
            guardItems.append(item("menu.focus_log", #selector(openFocusLog)))
            menu.addItem(submenu("menu.guard", guardItems))
        }

        menu.addItem(submenu("menu.agents", [
            item("menu.copy_hooks", #selector(copyClaudeHooks)),
            item("menu.open_agents", #selector(openAgentsFolder)),
        ]))

        menu.addItem(NSMenuItem.separator())

        menu.addItem(submenu("menu.sprites", [
            item("menu.open_sprites", #selector(openSpritesFolder)),
            item("menu.reload_sprites", #selector(reloadCustomSprites)),
        ]))

        var previewItems: [NSMenuItem] = []
        for (key, mode) in [("menu.preview_idle", PetMode.idle), ("menu.preview_typing", .typing),
                            ("menu.preview_alert", .backspace), ("menu.preview_exclaim", .exclaim),
                            ("menu.preview_question", .question)] {
            let i = item(key, #selector(selectMode(_:)), on: manualMode == mode)
            i.representedObject = mode.rawValue
            previewItems.append(i)
        }
        menu.addItem(submenu("menu.preview", previewItems))

        menu.addItem(NSMenuItem.separator())
        menu.addItem(item("menu.bubble", #selector(toggleBubble), on: showBubble))
        menu.addItem(item("menu.click_through", #selector(toggleClickThrough), on: clickThrough))

        menu.addItem(NSMenuItem.separator())
        for (key, sz) in [("menu.size_small", CGFloat(140)), ("menu.size_medium", 180), ("menu.size_large", 220)] {
            let i = item(key, #selector(selectSize(_:)), on: abs(petSize - sz) < 1)
            i.representedObject = Double(sz)
            menu.addItem(i)
        }

        var langItems: [NSMenuItem] = []
        for (title, value) in [(L10n.t("menu.lang_auto"), "auto"), ("English", "en"), ("中文", "zh")] {
            let i = NSMenuItem(title: title, action: #selector(selectLanguage(_:)), keyEquivalent: "")
            i.representedObject = value
            i.state = L10n.preference == value ? .on : .off
            langItems.append(i)
        }
        menu.addItem(submenu("menu.language", langItems))

        menu.addItem(NSMenuItem.separator())
        menu.addItem(item("menu.login", #selector(toggleLaunchAtLogin), on: SMAppService.mainApp.status == .enabled))
        menu.addItem(item("menu.about", #selector(showAbout)))
        menu.addItem(item("menu.quit", #selector(quitApp), key: "q"))

        return menu
    }

    private func rebuildMenu() {
        statusItem.menu = buildMenu()
    }

    private func showPomodoroSettingsMenu(relativeTo anchor: NSView) {
        let menu = NSMenu()

        let presets: [(String, Int, Int, Int)] = [
            (L10n.t("pomo.preset_classic"), 25, 5, 15),
            (L10n.t("pomo.preset_deep"), 50, 10, 20),
            (L10n.t("pomo.preset_45"), 45, 10, 15),
        ]
        for (label, f, s, l) in presets {
            let item = NSMenuItem(title: label, action: #selector(applyPreset(_:)), keyEquivalent: "")
            item.representedObject = [f, s, l]
            if config.focusMinutes == f && config.shortBreakMinutes == s {
                item.state = .on
            }
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem(title: L10n.t("pomo.custom"), action: #selector(promptCustomDurations), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())

        let chimeItem = NSMenuItem(title: L10n.t("pomo.chime"), action: #selector(toggleChime), keyEquivalent: "")
        chimeItem.state = config.chimeEnabled ? .on : .off
        menu.addItem(chimeItem)

        let pauseItem = NSMenuItem(title: L10n.t("pomo.pause_music"), action: #selector(togglePauseOnBreak), keyEquivalent: "")
        pauseItem.state = config.pauseMusicOnBreak ? .on : .off
        menu.addItem(pauseItem)

        if let fg = focusGuard {
            let breakItem = NSMenuItem(title: L10n.t("pomo.auto_break"), action: #selector(toggleAutoStartBreak), keyEquivalent: "")
            breakItem.state = fg.settings.autoStartBreak ? .on : .off
            menu.addItem(breakItem)
            let focusItem = NSMenuItem(title: L10n.t("pomo.auto_focus"), action: #selector(toggleAutoStartFocus), keyEquivalent: "")
            focusItem.state = fg.settings.autoStartFocus ? .on : .off
            menu.addItem(focusItem)
        }

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: L10n.t("pomo.reset_count"), action: #selector(resetCompletedCount), keyEquivalent: ""))

        isMenuOpen = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
        isMenuOpen = false
        handleCardHover(inside: false)
    }

    private func showPlaylistMenu(relativeTo anchor: NSView) {
        if tracks.isEmpty {
            openMusicPicker()
            return
        }
        let menu = NSMenu()
        for (idx, track) in tracks.enumerated() {
            let item = NSMenuItem(title: track.title, action: #selector(selectTrackFromMenu(_:)), keyEquivalent: "")
            item.tag = idx
            item.state = (idx == currentTrackIndex) ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: L10n.t("playlist.import"), action: #selector(menuImportMusic), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: L10n.t("playlist.clear"), action: #selector(menuClearPlaylist), keyEquivalent: ""))
        isMenuOpen = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4), in: anchor)
        isMenuOpen = false
        handleCardHover(inside: false)
    }

    // MARK: - Actions

    private func dismissActiveAlerts() {
        agentMonitor.dismissAlerts()
        updateFrame()
    }

    @objc private func handlePetClicked() {
        dismissActiveAlerts()
        if autoStartWork != nil {
            cancelAutoStart()
            showNotice(L10n.t("notice.autostart_cancelled"), pose: .question, duration: 2.5, style: .normal)
            return
        }
        if let label = focusGuard?.allowIfJustNagged() {
            showNotice(L10n.t("notice.allowed", ["label": label]), pose: .exclaim, duration: 3, style: .done)
            return
        }
        cancelNoticeSequence()
        pokePose = Bool.random() ? .exclaim : .question
        pokeText = L10n.t("poke")
        pokeStyle = .normal
        pokeUntil = Date().addingTimeInterval(2.6)
        updateFrame()
    }

    @objc private func menuTogglePomodoro() {
        togglePomodoroStartPause()
        rebuildMenu()
    }

    @objc private func selectMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let mode = PetMode(rawValue: raw) {
            manualMode = mode
            cancelNoticeSequence()
            pokeUntil = nil
            updateLayout(keepRightBottom: true)
            rebuildMenu()
            updateFrame()
            updatePomodoroAndMusicUI()
            updateMousePassthrough()
            savePomoState()
        }
    }

    @objc private func toggleBubble() {
        showBubble = !showBubble
        config.showBubble = showBubble
        saveConfig()
        rebuildMenu()
        updateFrame()
    }

    @objc private func toggleClickThrough() {
        clickThrough = !clickThrough
        config.clickThrough = clickThrough
        saveConfig()
        updateMousePassthrough()
        rebuildMenu()
    }

    @objc private func selectSize(_ sender: NSMenuItem) {
        if let sz = sender.representedObject as? Double {
            petSize = CGFloat(sz)
            config.petSize = sz
            saveConfig()
            updateLayout(keepRightBottom: true)
            rebuildMenu()
            updateFrame()
            updatePomodoroAndMusicUI()
        }
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        L10n.preference = value
        config.language = value
        saveConfig()
        pomodoroCardView.applyStrings()
        rebuildMenu()
        updatePomodoroAndMusicUI()
        updateFrame()
    }

    /// Where `Tether hook` lives: this very executable.
    private var hookBinaryPath: String {
        Bundle.main.executablePath ?? "/Applications/Tether.app/Contents/MacOS/Tether"
    }

    @objc private func copyClaudeHooks() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(AgentHook.claudeCodeConfig(binary: hookBinaryPath), forType: .string)
        showNotice(L10n.t("notice.hooks_copied"), pose: .exclaim, duration: 4, style: .done)
    }

    @objc private func openAgentsFolder() {
        TetherPaths.ensureDataDirs()
        NSWorkspace.shared.open(URL(fileURLWithPath: agentsDir))
    }

    @objc private func applyPreset(_ sender: NSMenuItem) {
        guard let vals = sender.representedObject as? [Int], vals.count == 3 else { return }
        config.focusMinutes = vals[0]
        config.shortBreakMinutes = vals[1]
        config.longBreakMinutes = vals[2]
        if pomoStatus == .idle {
            pomoRemainingSec = phaseTotalSeconds(pomoPhase)
        }
        saveConfig()
        updatePomodoroAndMusicUI()
    }

    @objc private func promptCustomDurations() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("custom.title")
        alert.informativeText = L10n.t("custom.info")
        alert.addButton(withTitle: L10n.t("btn.save"))
        alert.addButton(withTitle: L10n.t("btn.cancel"))

        let stack = NSStackView(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        stack.orientation = .horizontal
        stack.spacing = 8

        let fField = NSTextField(string: "\(config.focusMinutes)")
        let sField = NSTextField(string: "\(config.shortBreakMinutes)")
        let lField = NSTextField(string: "\(config.longBreakMinutes)")
        for field in [fField, sField, lField] {
            field.alignment = .center
            stack.addArrangedSubview(field)
        }
        alert.accessoryView = stack

        if alert.runModal() == .alertFirstButtonReturn {
            let f = max(1, min(180, Int(fField.stringValue) ?? config.focusMinutes))
            let s = max(1, min(60, Int(sField.stringValue) ?? config.shortBreakMinutes))
            let l = max(1, min(90, Int(lField.stringValue) ?? config.longBreakMinutes))
            config.focusMinutes = f
            config.shortBreakMinutes = s
            config.longBreakMinutes = l
            if pomoStatus == .idle {
                pomoRemainingSec = phaseTotalSeconds(pomoPhase)
            }
            saveConfig()
            updatePomodoroAndMusicUI()
        }
    }

    @objc private func toggleChime() {
        config.chimeEnabled = !config.chimeEnabled
        saveConfig()
    }

    @objc private func togglePauseOnBreak() {
        config.pauseMusicOnBreak = !config.pauseMusicOnBreak
        saveConfig()
    }

    @objc private func toggleAutoStartBreak() {
        focusGuard.updateSettings { $0.autoStartBreak.toggle() }
    }

    @objc private func toggleAutoStartFocus() {
        focusGuard.updateSettings { $0.autoStartFocus.toggle() }
        if !focusGuard.settings.autoStartFocus { cancelAutoStart() }
    }

    @objc private func resetCompletedCount() {
        config.completedCount = 0
        saveConfig()
        updatePomodoroAndMusicUI()
    }

    @objc private func selectTrackFromMenu(_ sender: NSMenuItem) {
        playTrack(at: sender.tag, autoPlay: true)
    }

    @objc private func menuImportMusic() {
        openMusicPicker()
    }

    @objc private func menuClearPlaylist() {
        audioPlayer?.stop()
        audioPlayer = nil
        tracks = []
        currentTrackIndex = -1
        config.musicDir = ""
        saveConfig()
        updatePomodoroAndMusicUI()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                showNotice(L10n.t("login.off"), pose: .question, duration: 3, style: .normal)
            } else {
                try service.register()
                if service.status == .requiresApproval {
                    showNotice(L10n.t("login.approve"), pose: .question, duration: 6, style: .attention)
                    SMAppService.openSystemSettingsLoginItems()
                } else {
                    showNotice(L10n.t(isInApplicationsFolder ? "login.on" : "login.on_move"),
                               pose: .exclaim, duration: isInApplicationsFolder ? 3 : 6, style: .done)
                }
            }
        } catch {
            showNotice(L10n.t("login.failed", ["error": error.localizedDescription]), pose: .backspace, duration: 6, style: .error)
        }
        rebuildMenu()
    }

    /// Login items remember the app's path: one inside build/ stops working when that folder is cleaned.
    private var isInApplicationsFolder: Bool {
        Bundle.main.bundlePath.hasPrefix("/Applications/")
            || Bundle.main.bundlePath.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.path + "/Applications/")
    }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSMutableAttributedString(string: L10n.t("about.credits") + "\n",
                                                attributes: [.font: NSFont.systemFont(ofSize: 11)])
        credits.append(NSAttributedString(string: "github.com/SylZ25/tether-pet", attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .link: URL(string: "https://github.com/SylZ25/tether-pet") as Any,
        ]))
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        credits.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Pomodoro Logic

    private func phaseTotalSeconds(_ phase: PomodoroPhase) -> TimeInterval {
        switch phase {
        case .focus: return TimeInterval(config.focusMinutes * 60)
        case .shortBreak: return TimeInterval(config.shortBreakMinutes * 60)
        case .longBreak: return TimeInterval(config.longBreakMinutes * 60)
        }
    }

    private func liveRemainingSeconds() -> TimeInterval {
        if pomoStatus == .running, let end = pomoEndDate {
            return max(0, end.timeIntervalSinceNow)
        }
        return max(0, pomoRemainingSec)
    }

    private func nextPhase(after current: PomodoroPhase) -> PomodoroPhase {
        if current == .focus {
            if config.completedCount > 0 && config.completedCount % config.longBreakInterval == 0 {
                return .longBreak
            }
            return .shortBreak
        }
        return .focus
    }

    private func switchPhase(_ phase: PomodoroPhase, autoStart: Bool) {
        pomoPhase = phase
        let total = phaseTotalSeconds(phase)
        pomoRemainingSec = total
        if autoStart {
            pomoStatus = .running
            pomoEndDate = Date().addingTimeInterval(total)
        } else {
            pomoStatus = .idle
            pomoEndDate = nil
        }
        updatePomodoroAndMusicUI()
        updateFrame()
        pomoStateChanged()
    }

    private func togglePomodoroStartPause() {
        cancelAutoStart()
        switch pomoStatus {
        case .running:
            pomoRemainingSec = liveRemainingSeconds()
            pomoStatus = .paused
            pomoEndDate = nil
        case .finished:
            let next = nextPhase(after: pomoPhase)
            if next == .focus && !askFocusTask() { return }
            switchPhase(next, autoStart: true)
            return
        case .paused:
            let rem = pomoRemainingSec > 0 ? pomoRemainingSec : phaseTotalSeconds(pomoPhase)
            pomoStatus = .running
            pomoEndDate = Date().addingTimeInterval(rem)
        case .idle:
            if pomoPhase == .focus && !askFocusTask() { return }
            let total = phaseTotalSeconds(pomoPhase)
            pomoRemainingSec = total
            pomoStatus = .running
            pomoEndDate = Date().addingTimeInterval(total)
        }
        updatePomodoroAndMusicUI()
        updateFrame()
        pomoStateChanged()
    }

    private func resetPomodoro() {
        cancelAutoStart()
        pomoStatus = .idle
        pomoRemainingSec = phaseTotalSeconds(pomoPhase)
        pomoEndDate = nil
        updatePomodoroAndMusicUI()
        updateFrame()
        pomoStateChanged()
    }

    // MARK: - Focus Guard & Pomodoro Persistence

    private func setupFocusGuard() {
        focusGuard = FocusGuard(dir: dataDir)
        focusGuard.remainingProvider = { [weak self] in
            self?.liveRemainingSeconds() ?? 0
        }
        focusGuard.onSay = { [weak self] text, pose, duration, style in
            self?.showNotice(text, pose: pose, duration: duration, style: style)
        }
        focusGuard.onStatsChanged = { [weak self] in
            self?.rebuildMenu()
        }
        focusGuard.onSettingsProblem = { [weak self] line, isError in
            self?.showNotice(line, pose: isError ? .backspace : .exclaim, duration: isError ? 7 : 3.5,
                             style: isError ? .error : .done)
        }
        focusGuard.beeminder.shouldSuppressNudge = { [weak self] in
            guard let self = self else { return false }
            return self.pomoPhase == .focus && self.pomoStatus == .running
        }
        focusGuard.beeminder.onReminder = { [weak self] event in
            self?.handleBeeminderReminder(event)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.focusGuard?.beeminder.refreshStatus()
        }
    }

    /// Asks what this focus round is for. Returns false if the user cancelled (don't start).
    private func askFocusTask() -> Bool {
        focusGuard.reloadSettings()
        let s = focusGuard.settings
        guard s.enabled && s.askTaskOnStart else {
            pendingFocusTask = ""
            return true
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("task.title")
        alert.addButton(withTitle: L10n.t("btn.start"))
        alert.addButton(withTitle: L10n.t("btn.cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = s.lastTask
        field.placeholderString = L10n.t("task.placeholder")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        let task = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingFocusTask = task
        focusGuard.updateSettings { $0.lastTask = task }
        return true
    }

    private func pomoStateChanged() {
        syncPauseLimit(announce: true)
        savePomoState()
        syncFocusGuard()
    }

    /// A pause lasts at most pauseMaxMin minutes; then the timer carries on by itself.
    private func syncPauseLimit(announce: Bool) {
        guard pomoStatus == .paused else {
            pausedAt = nil
            pauseLimitWork?.cancel()
            pauseLimitWork = nil
            return
        }
        let limit = pauseLimitSeconds()
        guard limit > 0 else { return }
        if pausedAt == nil {
            pausedAt = Date()
            if announce {
                showNotice(L10n.t("notice.pause_limit", ["n": "\(Int(ceil(limit / 60)))"]), pose: .question, duration: 3.5, style: .normal)
            }
        }
        guard pauseLimitWork == nil, let since = pausedAt else { return }
        let wait = max(1, limit - Date().timeIntervalSince(since))
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pauseLimitWork = nil
            guard self.pomoStatus == .paused else { return }
            let focus = self.pomoPhase == .focus
            self.togglePomodoroStartPause()
            self.rebuildMenu()
            self.showNotice(L10n.t(focus ? "notice.pause_over_focus" : "notice.pause_over_break"), pose: .exclaim, duration: 4, style: .attention)
        }
        pauseLimitWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    private func pauseLimitSeconds() -> TimeInterval {
        max(0, (focusGuard?.settings.pauseMaxMin ?? 0) * 60)
    }

    /// Start / pause / stop watching so it follows the focus timer.
    private func syncFocusGuard() {
        guard let fg = focusGuard else { return }
        let focusRunning = pomoPhase == .focus && pomoStatus == .running
        if focusRunning && fg.settings.enabled {
            if !fg.isActive {
                let resumed = pendingFocusTask == nil
                fg.start(task: pendingFocusTask ?? restoredFocusTask, resumed: resumed, autoStarted: nextFocusAutoStarted)
                nextFocusAutoStarted = false
                pendingFocusTask = nil
                restoredFocusTask = ""
                savePomoState()
            } else if fg.isSuspended {
                fg.resume()
            }
        } else if fg.isActive {
            if pomoPhase == .focus && pomoStatus == .paused {
                fg.suspend()
            } else {
                fg.finish(completed: false)
            }
        }
        rebuildMenu()
    }

    private struct PomoSavedState: Codable {
        var mode: String
        var phase: PomodoroPhase
        var status: String
        var remainingSec: Double
        var endEpoch: Double?
        var task: String
        var pausedEpoch: Double?
    }

    private func savePomoState() {
        let state = PomoSavedState(
            mode: manualMode.rawValue,
            phase: pomoPhase,
            status: pomoStatus.rawValue,
            remainingSec: liveRemainingSeconds(),
            endEpoch: pomoEndDate?.timeIntervalSince1970,
            task: focusGuard?.isActive == true ? focusGuard.task : (pendingFocusTask ?? ""),
            pausedEpoch: pausedAt?.timeIntervalSince1970
        )
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: URL(fileURLWithPath: pomoStatePath), options: .atomic)
        }
    }

    private func restorePomoState() {
        guard let data = FileManager.default.contents(atPath: pomoStatePath),
              let s = try? JSONDecoder().decode(PomoSavedState.self, from: data) else { return }
        if let mode = PetMode(rawValue: s.mode), mode == .auto || mode == .pomodoro {
            manualMode = mode
        }
        pomoPhase = s.phase
        restoredFocusTask = s.task
        switch PomodoroStatus(rawValue: s.status) ?? .idle {
        case .running:
            if let end = s.endEpoch, end > Date().timeIntervalSince1970 + 1 {
                pomoStatus = .running
                pomoEndDate = Date(timeIntervalSince1970: end)
                pomoRemainingSec = end - Date().timeIntervalSince1970
            } else {
                pomoStatus = .finished
                pomoRemainingSec = 0
            }
        case .paused:
            pomoStatus = .paused
            pomoRemainingSec = max(1, s.remainingSec)
            pausedAt = s.pausedEpoch.map { Date(timeIntervalSince1970: $0) } ?? Date()
        case .finished:
            pomoStatus = .finished
            pomoRemainingSec = 0
        case .idle:
            pomoStatus = .idle
            pomoRemainingSec = phaseTotalSeconds(pomoPhase)
        }
    }

    @objc private func toggleFocusGuard() {
        focusGuard.updateSettings { $0.enabled.toggle() }
        syncFocusGuard()
    }

    @objc private func toggleAskFocusTask() {
        focusGuard.updateSettings { $0.askTaskOnStart.toggle() }
        rebuildMenu()
    }

    @objc private func selectJudge(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        focusGuard.updateSettings { $0.judge = value }
        rebuildMenu()
    }

    @objc private func openSpritesFolder() {
        try? FileManager.default.createDirectory(atPath: customSpritesDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(URL(fileURLWithPath: customSpritesDir))
    }

    @objc private func reloadCustomSprites() {
        loadSprites()
        updateStatusBarIcon()
        updateFrame()
        showNotice(L10n.t("notice.sprites_reloaded"), pose: .exclaim, duration: 2.5, style: .done)
    }

    @objc private func promptAPIKey() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.t("apikey.title")
        alert.informativeText = L10n.t("apikey.info")
        alert.addButton(withTitle: L10n.t("btn.save"))
        alert.addButton(withTitle: L10n.t("btn.cancel"))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = focusGuard.hasAPIKey ? L10n.t("apikey.is_set") : "sk-…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        focusGuard.setAPIKey(field.stringValue)
        if focusGuard.hasAPIKey {
            focusGuard.updateSettings { $0.judge = "openai" }
            rebuildMenu()
            testFocusJudge()
        } else {
            rebuildMenu()
            showNotice(L10n.t("notice.api_key_removed"), pose: .question, duration: 3, style: .normal)
        }
    }

    @objc private func promptBeeminder() {
        NSApp.activate(ignoringOtherApps: true)
        let bee = focusGuard.beeminder
        let alert = NSAlert()
        alert.messageText = "Beeminder"
        alert.addButton(withTitle: L10n.t("btn.save"))
        alert.addButton(withTitle: L10n.t("btn.cancel"))
        let goalField = NSTextField(frame: NSRect(x: 0, y: 32, width: 300, height: 24))
        goalField.stringValue = focusGuard.settings.beeminderGoal
        goalField.placeholderString = L10n.t("bee.goal_placeholder")
        let tokenField = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        tokenField.placeholderString = bee.hasToken ? L10n.t("bee.token_is_set") : L10n.t("bee.token_placeholder")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 56))
        box.addSubview(goalField)
        box.addSubview(tokenField)
        alert.accessoryView = box
        alert.window.initialFirstResponder = goalField
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let goal = goalField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let pasted = Beeminder.parsePasted(tokenField.stringValue)
        if goal.isEmpty && pasted.token.isEmpty {
            bee.setToken("")
            focusGuard.updateSettings { $0.beeminderGoal = ""; $0.beeminderUser = "" }
            rebuildMenu()
            showNotice(L10n.t("notice.bee_disconnected"), pose: .question, duration: 3, style: .normal)
            return
        }
        if !pasted.token.isEmpty {
            bee.setToken(pasted.token)
        }
        focusGuard.updateSettings { s in
            s.beeminderGoal = goal
            if !pasted.token.isEmpty { s.beeminderUser = pasted.user ?? "" }
        }
        rebuildMenu()
        showNotice(L10n.t("notice.connecting"), pose: .question, duration: 25, style: .normal)
        bee.check { [weak self] line, ok, user in
            guard let self = self else { return }
            if ok, let user = user, user != self.focusGuard.settings.beeminderUser {
                self.focusGuard.updateSettings { $0.beeminderUser = user }
            }
            if ok {
                bee.flush()
                bee.refreshStatus()
            }
            self.rebuildMenu()
            self.showNotice(line, pose: .exclaim, duration: 4, style: ok ? .done : .error)
        }
    }

    @objc private func testFocusJudge() {
        showNotice(L10n.t("notice.testing_judge"), pose: .question, duration: 25, style: .normal)
        focusGuard.testJudge { [weak self] result, ok in
            self?.showNotice(result, pose: .exclaim, duration: 4, style: ok ? .done : .error)
        }
    }

    @objc private func openFocusGuardSettings() {
        openInEditor(focusGuard.settingsFilePath)
    }

    @objc private func openFocusLog() {
        let path = focusGuard.logFilePath
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: Data())
        }
        openInEditor(path)
    }

    /// Opens in whatever the user picked for .json files (VS Code, BBEdit…); TextEdit only as a last resort,
    /// because its smart quotes break JSON (the loader repairs those, but better not to need it).
    private func openInEditor(_ path: String) {
        let url = URL(fileURLWithPath: path)
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func skipPomodoroPhase() {
        cancelAutoStart()
        let next = nextPhase(after: pomoPhase)
        switchPhase(next, autoStart: false)
    }

    private func handlePomodoroFinished() {
        let wasFocus = (pomoPhase == .focus)
        if wasFocus {
            config.completedCount += 1
            saveConfig()
        }
        pomoStatus = .finished
        pomoRemainingSec = 0
        pomoEndDate = nil

        if config.chimeEnabled {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        if wasFocus && config.pauseMusicOnBreak {
            audioPlayer?.pause()
        }

        pokePose = .exclaim
        pokeText = L10n.t(wasFocus ? "notice.focus_done" : "notice.break_done")
        pokeStyle = .done
        pokeUntil = Date().addingTimeInterval(5.0)
        if wasFocus, let summary = focusGuard?.finish(completed: true, roundMinutes: phaseTotalSeconds(.focus) / 60) {
            pokeText = focusGuard.reportLine(summary)
            pokeStyle = summary.slips == 0 ? .done : .attention
            pokeUntil = Date().addingTimeInterval(9.0)
        }

        updatePomodoroAndMusicUI()
        updateFrame()
        pomoStateChanged()
        scheduleAutoStart(afterFocus: wasFocus)
    }

    /// After focus: start the break right away. After a break: count down, then start focus.
    private func scheduleAutoStart(afterFocus: Bool) {
        cancelAutoStart()
        guard let fg = focusGuard else { return }
        fg.reloadSettings()
        let s = fg.settings
        if afterFocus {
            // Nobody at the computer: stop the cycle here instead of looping on.
            guard s.autoStartBreak, !fg.lastRoundAway else { return }
            switchPhase(nextPhase(after: .focus), autoStart: true)
            return
        }
        guard s.autoStartFocus else { return }
        let secs = max(1, s.autoStartCountdownSec)
        showNotice(L10n.t("notice.autostart", ["n": "\(Int(secs))"]), pose: .exclaim, duration: secs, style: .attention)
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.autoStartWork = nil
            guard self.manualMode == .pomodoro, self.pomoStatus == .finished, self.pomoPhase != .focus else { return }
            let settings = self.focusGuard.settings
            self.pendingFocusTask = settings.askTaskOnStart ? settings.lastTask : ""
            self.nextFocusAutoStarted = true
            self.switchPhase(.focus, autoStart: true)
        }
        autoStartWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + secs, execute: work)
    }

    private func cancelAutoStart() {
        autoStartWork?.cancel()
        autoStartWork = nil
    }

    // MARK: - Local Music Logic

    private func cancelNoticeSequence() {
        noticeWorkItems.forEach { $0.cancel() }
        noticeWorkItems.removeAll()
    }

    private func showNotice(_ text: String, pose: PetPose = .exclaim, duration: TimeInterval = 3.2, style: BubbleStyle = .normal) {
        cancelNoticeSequence()
        pokePose = pose
        pokeText = text
        pokeStyle = style
        pokeUntil = Date().addingTimeInterval(duration)
        updateFrame()
    }

    private func showNoticeSequence(
        _ steps: [(text: String, pose: PetPose, duration: TimeInterval)],
        style: BubbleStyle = .normal,
        initialDelay: TimeInterval = 0
    ) {
        cancelNoticeSequence()
        guard !steps.isEmpty else { return }
        var offset = max(0, initialDelay)
        for step in steps {
            if offset == 0 {
                pokePose = step.pose
                pokeText = step.text
                pokeStyle = style
                pokeUntil = Date().addingTimeInterval(step.duration)
                updateFrame()
            } else {
                let item = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.pokePose = step.pose
                    self.pokeText = step.text
                    self.pokeStyle = style
                    self.pokeUntil = Date().addingTimeInterval(step.duration)
                    self.updateFrame()
                }
                noticeWorkItems.append(item)
                DispatchQueue.main.asyncAfter(deadline: .now() + offset, execute: item)
            }
            offset += step.duration
        }
    }

    private func formatPledge(_ amount: Double) -> String {
        if amount.rounded() == amount {
            return "$\(Int(amount))"
        }
        return String(format: "$%.2f", amount)
    }

    private func handleBeeminderReminder(_ event: Beeminder.ReminderEvent) {
        let limsum = event.status.limsum.isEmpty ? L10n.t("bee.a_bit_more") : event.status.limsum
        let pledgeText = event.chargedPledge > 0 ? formatPledge(event.chargedPledge) : ""
        let delay: TimeInterval
        if let until = pokeUntil, until > Date() {
            delay = until.timeIntervalSinceNow + 0.4
        } else {
            delay = 0
        }

        let pair: (String, String)
        let poses: (PetPose, PetPose)
        let style: BubbleStyle
        switch event.kind {
        case .t1_6h:
            pair = L10n.pair("bee.6h", ["limsum": limsum])
            poses = (.question, .exclaim)
            style = .normal
        case .t2_2h:
            pair = L10n.pair("bee.2h", ["limsum": limsum])
            poses = (.exclaim, .question)
            style = .attention
        case .t3_30m:
            let charge = pledgeText.isEmpty ? L10n.t("bee.30m_charge") : L10n.t("bee.30m_charge_amount", ["pledge": pledgeText])
            pair = L10n.pair("bee.30m", ["limsum": limsum, "charge": charge])
            poses = (.exclaim, .exclaim)
            style = .error
        case .saved:
            pair = L10n.pair("bee.saved")
            poses = (.exclaim, .idle)
            style = .done
        case .derailed:
            let charged = pledgeText.isEmpty ? L10n.t("bee.derailed_plain") : L10n.t("bee.derailed_amount", ["pledge": pledgeText])
            pair = L10n.pair("bee.derailed", ["charged": charged])
            poses = (.exclaim, .exclaim)
            style = .attention
        }

        showNoticeSequence([
            (pair.0, poses.0, 3.6),
            (pair.1, poses.1, 4.4),
        ], style: style, initialDelay: delay)
    }

    private func openMusicPicker() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSOpenPanel()
            panel.title = L10n.t("music.panel_title")
            panel.message = L10n.t("music.panel_message")
            panel.prompt = L10n.t("music.panel_prompt")
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.level = .modalPanel
            panel.begin { [weak self] response in
                guard let self = self, response == .OK, !panel.urls.isEmpty else { return }
                self.importMusicURLs(panel.urls)
            }
        }
    }

    private func importMusicURLs(_ urls: [URL]) {
        var collected: [AudioTrack] = []
        var pickedDirPath: String?

        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                pickedDirPath = url.path
                collected.append(contentsOf: scanAudioFiles(in: url))
            } else if audioExtensions.contains(url.pathExtension.lowercased()) {
                let title = url.deletingPathExtension().lastPathComponent
                collected.append(AudioTrack(url: url, title: title))
            }
        }

        guard !collected.isEmpty else {
            showNotice(L10n.t("music.none_found"), pose: .question)
            return
        }

        if let dirPath = pickedDirPath {
            config.musicDir = dirPath
            saveConfig()
            tracks = collected
            playTrack(at: 0, autoPlay: true)
            showNotice(L10n.t("music.imported_folder", ["n": "\(collected.count)"]), pose: .exclaim)
        } else {
            let startIdx = tracks.count
            tracks.append(contentsOf: collected)
            if audioPlayer == nil || audioPlayer?.isPlaying == false {
                playTrack(at: startIdx, autoPlay: true)
            } else {
                updatePomodoroAndMusicUI()
            }
            showNotice(L10n.t("music.added", ["n": "\(collected.count)"]), pose: .exclaim)
        }
    }

    private func scanAudioFiles(in dirURL: URL, maxDepth: Int = 2) -> [AudioTrack] {
        let fm = FileManager.default
        var results: [AudioTrack] = []
        func walk(_ current: URL, depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: current, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
                return
            }
            let sorted = items.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            for item in sorted {
                let isDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                if isDir {
                    if depth < maxDepth { walk(item, depth: depth + 1) }
                } else if audioExtensions.contains(item.pathExtension.lowercased()) {
                    results.append(AudioTrack(url: item, title: item.deletingPathExtension().lastPathComponent))
                }
            }
        }
        walk(dirURL, depth: 0)
        return results
    }

    private func loadTracksFromDirectory(_ dirURL: URL, autoPlay: Bool) {
        let scanned = scanAudioFiles(in: dirURL)
        tracks = scanned
        if !tracks.isEmpty {
            playTrack(at: 0, autoPlay: autoPlay)
        }
    }

    private func findFFmpegPath() -> String? {
        ToolLocator.find("ffmpeg")
    }

    private func cachedM4AURL(for sourceURL: URL) -> URL {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(sourceURL.path)|\(Int(mtime))"
        let digest = SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return URL(fileURLWithPath: "\(audioCacheDir)/\(digest).m4a")
    }

    private func startAudioPlayer(with url: URL, title: String, autoPlay: Bool) {
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = config.volume
            player.prepareToPlay()
            audioPlayer = player
            if autoPlay {
                player.play()
            }
        } catch {
            audioPlayer = nil
            showNotice(L10n.t("music.cannot_play", ["title": title]), pose: .backspace)
        }
        updatePomodoroAndMusicUI()
    }

    private func playTrack(at index: Int, autoPlay: Bool) {
        guard index >= 0 && index < tracks.count else { return }
        currentTrackIndex = index
        let track = tracks[index]
        let ext = track.url.pathExtension.lowercased()

        if transcodeExtensions.contains(ext) {
            let outURL = cachedM4AURL(for: track.url)
            if FileManager.default.fileExists(atPath: outURL.path) {
                startAudioPlayer(with: outURL, title: track.title, autoPlay: autoPlay)
                return
            }
            guard let ffmpeg = findFFmpegPath() else {
                showNotice(L10n.t("music.no_ffmpeg", ["ext": ext]), pose: .backspace)
                return
            }
            audioPlayer?.stop()
            audioPlayer = nil
            updatePomodoroAndMusicUI()

            let cacheDir = audioCacheDir
            let srcPath = track.url.path
            let dstPath = outURL.path
            let title = track.title

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                try? FileManager.default.createDirectory(atPath: cacheDir, withIntermediateDirectories: true)
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: ffmpeg)
                proc.arguments = ["-y", "-v", "error", "-i", srcPath, "-vn", "-c:a", "aac", "-b:a", "192k", dstPath]
                let ok: Bool
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    ok = (proc.terminationStatus == 0) && FileManager.default.fileExists(atPath: dstPath)
                } catch {
                    ok = false
                }
                DispatchQueue.main.async {
                    guard let self = self, self.currentTrackIndex == index else { return }
                    if ok {
                        self.startAudioPlayer(with: outURL, title: title, autoPlay: autoPlay)
                    } else {
                        self.showNotice(L10n.t("music.decode_failed", ["title": title]), pose: .backspace)
                    }
                }
            }
            return
        }

        startAudioPlayer(with: track.url, title: track.title, autoPlay: autoPlay)
    }

    private func toggleMusicPlayPause() {
        if tracks.isEmpty {
            openMusicPicker()
            return
        }
        if audioPlayer == nil {
            playTrack(at: max(0, currentTrackIndex), autoPlay: true)
            return
        }
        if let player = audioPlayer {
            if player.isPlaying {
                player.pause()
            } else {
                player.play()
            }
        }
        updatePomodoroAndMusicUI()
    }

    private func playAdjacentTrack(step: Int) {
        guard !tracks.isEmpty else { return }
        if config.playMode == .shuffle && tracks.count > 1 {
            var next = currentTrackIndex
            while next == currentTrackIndex {
                next = Int.random(in: 0..<tracks.count)
            }
            playTrack(at: next, autoPlay: true)
            return
        }
        let next = (currentTrackIndex + step + tracks.count) % tracks.count
        playTrack(at: next, autoPlay: true)
    }

    private func cyclePlayMode() {
        switch config.playMode {
        case .list: config.playMode = .single
        case .single: config.playMode = .shuffle
        case .shuffle: config.playMode = .list
        }
        saveConfig()
        updatePomodoroAndMusicUI()
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        guard flag, !tracks.isEmpty else { return }
        if config.playMode == .single {
            player.currentTime = 0
            player.play()
        } else {
            playAdjacentTrack(step: 1)
        }
    }

    // MARK: - Formatting & Tick

    private func formatClock(_ sec: TimeInterval) -> String {
        let whole = max(0, Int(ceil(sec)))
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }

    private func formatMedia(_ sec: TimeInterval) -> String {
        let whole = max(0, Int(floor(sec)))
        return String(format: "%02d:%02d", whole / 60, whole % 60)
    }

    private func tick() {
        if focusGuard?.reloadIfChanged() == true {
            rebuildMenu()
        }
        if pomoStatus == .running, let end = pomoEndDate {
            let rem = end.timeIntervalSinceNow
            if rem <= 0 {
                handlePomodoroFinished()
                return
            }
            pomoRemainingSec = rem
        }
        updateFrame()
        if manualMode == .pomodoro {
            updatePomodoroAndMusicUI()
        }
        updateMousePassthrough()
    }

    private func updatePomodoroAndMusicUI() {
        guard pomodoroCardView != nil else { return }
        let rem = liveRemainingSeconds()
        let total = phaseTotalSeconds(pomoPhase)
        let progress = total > 0 ? (total - rem) / total : 0

        pomodoroCardView.updateTimer(
            phase: pomoPhase,
            status: pomoStatus,
            clockText: formatClock(rem),
            progress: progress,
            completed: config.completedCount
        )

        let title = (currentTrackIndex >= 0 && currentTrackIndex < tracks.count) ? tracks[currentTrackIndex].title : ""
        let cur = audioPlayer?.currentTime ?? 0
        let dur = audioPlayer?.duration ?? 0
        let ratio = (!isScrubbingMusic && dur > 0) ? (cur / dur) : (dur > 0 ? cur / dur : 0)

        pomodoroCardView.updateMusic(
            title: title,
            currentTime: formatMedia(cur),
            durationTime: formatMedia(dur),
            ratio: ratio,
            isPlaying: audioPlayer?.isPlaying ?? false,
            playMode: config.playMode,
            volume: config.volume,
            trackCount: tracks.count
        )
    }

    // MARK: - Agent Monitoring

    private func resolveAutoStatuses() -> [ActiveStatus] {
        agentMonitor.watchDirs = focusGuard?.settings.agentWatchDirs ?? []
        return agentMonitor.statuses()
    }

    // MARK: - Frame Render

    private func updateFrame() {
        let isPomo = (manualMode == .pomodoro)
        let bubbleOriginX: CGFloat = isPomo ? 8 : 6
        let bubbleWidth: CGFloat = isPomo ? max(160, petSize + 20) : (window.frame.width - 12)
        let bubbleBaseY: CGFloat = isPomo ? (imageView.frame.maxY + 4) : (petSize + 6)

        let autoStatuses = resolveAutoStatuses()
        if isPomo {
            let activeCount = agentBoxView.update(statuses: autoStatuses)
            if activeCount != lastActiveAgentCount {
                lastActiveAgentCount = activeCount
                updatePomodoroSubframes(animated: true)
            }
        }

        if let until = pokeUntil, Date() < until {
            setPetPose(pokePose)
            bubbleView.setText(pokeText, visible: showBubble, originX: bubbleOriginX, baseY: bubbleBaseY, width: bubbleWidth, style: pokeStyle)
            return
        }
        pokeUntil = nil

        let effectiveState: String
        let bubbleText: String
        let bubbleStyle: BubbleStyle

        switch manualMode {
        case .auto:
            effectiveState = autoStatuses.first?.state ?? "idle"
            bubbleText = autoStatuses.map { $0.detail }.joined(separator: "\n")
            bubbleStyle = autoStatuses.first?.bubbleStyle ?? .normal
        case .pomodoro:
            switch pomoStatus {
            case .running:
                if pomoPhase == .focus {
                    effectiveState = "typing"
                    bubbleText = ""
                    bubbleStyle = .normal
                } else {
                    effectiveState = "idle"
                    bubbleText = L10n.t("bubble.break")
                    bubbleStyle = .done
                }
            case .paused:
                effectiveState = "thinking"
                if let since = pausedAt, pauseLimitSeconds() > 0 {
                    let left = max(0, pauseLimitSeconds() - Date().timeIntervalSince(since))
                    bubbleText = L10n.t("bubble.paused_limit", ["n": "\(Int(ceil(left / 60)))"])
                } else {
                    bubbleText = L10n.t("bubble.paused")
                }
                bubbleStyle = .normal
            case .finished:
                effectiveState = "waiting"
                bubbleText = L10n.t(pomoPhase == .focus ? "bubble.focus_finished" : "bubble.break_finished")
                bubbleStyle = .attention
            case .idle:
                effectiveState = "idle"
                bubbleText = ""
                bubbleStyle = .normal
            }
        case .idle:
            effectiveState = "idle"
            bubbleText = ""
            bubbleStyle = .normal
        case .typing:
            effectiveState = "typing"
            bubbleText = L10n.t("preview.typing")
            bubbleStyle = .normal
        case .backspace:
            effectiveState = "backspace"
            bubbleText = L10n.t("preview.alert")
            bubbleStyle = .error
        case .exclaim:
            effectiveState = "waiting"
            bubbleText = L10n.t("preview.exclaim")
            bubbleStyle = .attention
        case .question:
            effectiveState = "thinking"
            bubbleText = L10n.t("preview.question")
            bubbleStyle = .normal
        }

        let pose: PetPose
        switch effectiveState {
        case "typing":
            typingTick += 1
            pose = (typingTick % 2 == 0) ? .left : .right
        case "backspace":
            pose = .backspace
        case "thinking":
            pose = .question
        case "waiting", "done":
            pose = .exclaim
        default:
            pose = .idle
        }

        setPetPose(pose)
        bubbleView.setText(bubbleText, visible: showBubble && !bubbleText.isEmpty, originX: bubbleOriginX, baseY: bubbleBaseY, width: bubbleWidth, style: bubbleStyle)
    }
}

// `Tether hook <agent> <event>`: called by coding agents' hooks, writes their status and exits.
if CommandLine.arguments.count >= 2 && CommandLine.arguments[1] == "hook" {
    exit(AgentHook.run(Array(CommandLine.arguments.dropFirst(2))))
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()

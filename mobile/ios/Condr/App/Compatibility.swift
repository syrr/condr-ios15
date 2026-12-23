import SwiftUI
import UIKit

// iOS 15 fallback shims (unofficial fork; see docs/ios15-fallback.md). Upstream targets
// iOS 26; this file backports the slice of newer SwiftUI/Foundation the app uses so the
// rest of the sources stay as close to upstream as possible. Visual effects degrade to
// materials and plain transitions; nothing here changes behaviour.

// MARK: - Localized strings (iOS 16)

/// Only English ships, so a resource is its key, looked up in Localizable.strings.
typealias LocalizedStringResource = String

extension String {
    init(localized key: String) {
        self = NSLocalizedString(key, comment: "")
    }
}

// MARK: - Duration and Task.sleep(for:) (iOS 16)

nonisolated struct Duration: Equatable, Sendable {
    let nanoseconds: UInt64
    static let zero = Duration(nanoseconds: 0)
    static func seconds(_ value: Double) -> Duration {
        Duration(nanoseconds: UInt64(max(0, value) * 1_000_000_000))
    }
    static func milliseconds(_ value: Double) -> Duration {
        Duration(nanoseconds: UInt64(max(0, value) * 1_000_000))
    }
}

extension Task where Success == Void, Failure == Never {
    static func sleep(for duration: Duration) async throws {
        try await Task<Never, Never>.sleep(nanoseconds: duration.nanoseconds)
    }
}

// MARK: - Mutex (Synchronization, iOS 18)

nonisolated final class Mutex<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) {
        self.value = value
    }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

// MARK: - Push in the environment (optional, so no EnvironmentObject)

private struct PushKey: EnvironmentKey {
    static let defaultValue: Push? = nil
}

extension EnvironmentValues {
    var push: Push? {
        get { self[PushKey.self] }
        set { self[PushKey.self] = newValue }
    }
}

// MARK: - NavigationStack / NavigationLink(value:) / navigationDestination (iOS 16)
//
// The stack is a NavigationView whose pushed screens are driven by the path binding:
// navigationDestination renders one hidden link per path element, active while that
// element is in the path, so programmatic path changes (a banner opening a Pane, a
// forgotten Device dropping its routes) push and pop exactly as upstream's stack does,
// and the back button truncates the path. NavigationLink(value:) appends to the path.

private struct NavPathKey: EnvironmentKey {
    static let defaultValue: Binding<[AnyHashable]>? = nil
}

extension EnvironmentValues {
    var navPath: Binding<[AnyHashable]>? {
        get { self[NavPathKey.self] }
        set { self[NavPathKey.self] = newValue }
    }
}

struct NavigationStack<Route: Hashable, Root: View>: View {
    @Binding var path: [Route]
    @ViewBuilder let root: Root

    init(path: Binding<[Route]>, @ViewBuilder root: () -> Root) {
        _path = path
        self.root = root()
    }

    var body: some View {
        NavigationView {
            root.environment(
                \.navPath,
                Binding(
                    get: { path.map { AnyHashable($0) } },
                    set: { path = $0.compactMap { $0.base as? Route } }))
        }
        .navigationViewStyle(.stack)
    }
}

struct NavigationLink<Label: View>: View {
    let value: AnyHashable
    /// List and Form rows show the disclosure chevron the system link would.
    var chevron = false
    @ViewBuilder let label: Label
    @Environment(\.navPath) private var navPath

    init<Route: Hashable>(value: Route, chevron: Bool = false, @ViewBuilder label: () -> Label) {
        self.value = AnyHashable(value)
        self.chevron = chevron
        self.label = label()
    }

    var body: some View {
        Button {
            navPath?.wrappedValue.append(value)
        } label: {
            HStack(spacing: 8) {
                label
                if chevron {
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
    }
}

extension NavigationLink where Label == Text {
    init<Route: Hashable>(_ title: LocalizedStringKey, value: Route) {
        self.value = AnyHashable(value)
        chevron = true
        label = Text(title)
    }
}

private struct NavigationDestinationModifier<Route: Hashable, Destination: View>: ViewModifier {
    let destination: (Route) -> Destination
    @Environment(\.navPath) private var navPath

    func body(content: Content) -> some View {
        content.background {
            if let navPath {
                ForEach(Array(navPath.wrappedValue.enumerated()), id: \.offset) { index, element in
                    if let route = element.base as? Route {
                        SwiftUI.NavigationLink(
                            destination: destination(route),
                            isActive: Binding(
                                get: { navPath.wrappedValue.count > index },
                                set: { active in
                                    if !active, navPath.wrappedValue.count > index {
                                        navPath.wrappedValue = Array(
                                            navPath.wrappedValue.prefix(index))
                                    }
                                })
                        ) { EmptyView() }
                        .hidden()
                    }
                }
            }
        }
    }
}

extension View {
    func navigationDestination<Route: Hashable, Destination: View>(
        for route: Route.Type, @ViewBuilder destination: @escaping (Route) -> Destination
    ) -> some View {
        modifier(NavigationDestinationModifier(destination: destination))
    }
}

// MARK: - onChange two-parameter / initial / no-parameter (iOS 17)

private struct OnChangeModifier<Value: Equatable>: ViewModifier {
    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void
    @State private var old: Value?

    func body(content: Content) -> some View {
        content
            .onAppear {
                if initial { action(value, value) }
                old = value
            }
            .onChange(of: value) { new in
                action(old ?? new, new)
                old = new
            }
    }
}

extension View {
    func onChange<Value: Equatable>(
        of value: Value, initial: Bool = false, perform action: @escaping (Value, Value) -> Void
    ) -> some View {
        modifier(OnChangeModifier(value: value, initial: initial, action: action))
    }

    func onChange<Value: Equatable>(
        of value: Value, perform action: @escaping () -> Void
    ) -> some View {
        onChange(of: value) { _ in action() }
    }
}

// MARK: - Liquid Glass (iOS 26) as material

struct Glass {
    var tintColor: Color?
    static var regular: Glass { Glass() }
    func interactive(_ enabled: Bool = true) -> Glass { self }
    func tint(_ color: Color) -> Glass {
        var copy = self
        copy.tintColor = color
        return copy
    }
}

struct GlassEffectContainer<Content: View>: View {
    var spacing: CGFloat = 0
    @ViewBuilder let content: Content
    var body: some View { content }
}

extension View {
    func glassEffect<S: Shape>(_ glass: Glass, in shape: S) -> some View {
        background {
            shape.fill(.ultraThinMaterial)
                .overlay {
                    if let tint = glass.tintColor {
                        shape.fill(tint.opacity(0.85))
                    }
                }
                .overlay { shape.stroke(Color.primary.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle {
    static var glassProminent: BorderedProminentButtonStyle { .borderedProminent }
}

// MARK: - Sensory feedback (iOS 17) as UIKit haptics

struct SensoryFeedback {
    enum Kind { case success, warning, error, selection, impact }
    let kind: Kind
    var weight: UIImpactFeedbackGenerator.FeedbackStyle = .medium
    var intensity: CGFloat = 1

    static var success: SensoryFeedback { SensoryFeedback(kind: .success) }
    static var warning: SensoryFeedback { SensoryFeedback(kind: .warning) }
    static var error: SensoryFeedback { SensoryFeedback(kind: .error) }
    static var selection: SensoryFeedback { SensoryFeedback(kind: .selection) }

    enum Weight { case light, medium, heavy }
    static func impact(weight: Weight, intensity: Double = 1) -> SensoryFeedback {
        var feedback = SensoryFeedback(kind: .impact)
        feedback.weight =
            switch weight {
            case .light: .light
            case .medium: .medium
            case .heavy: .heavy
            }
        feedback.intensity = CGFloat(intensity)
        return feedback
    }

    func play() {
        switch kind {
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .error:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        case .selection:
            UISelectionFeedbackGenerator().selectionChanged()
        case .impact:
            UIImpactFeedbackGenerator(style: weight).impactOccurred(intensity: intensity)
        }
    }
}

extension View {
    func sensoryFeedback<Trigger: Equatable>(
        _ feedback: SensoryFeedback, trigger: Trigger
    ) -> some View {
        onChange(of: trigger) { _ in feedback.play() }
    }

    func sensoryFeedback<Trigger: Equatable>(
        _ feedback: SensoryFeedback, trigger: Trigger,
        condition: @escaping (Trigger, Trigger) -> Bool
    ) -> some View {
        modifier(
            SensoryFeedbackModifier(feedback: { old, new in condition(old, new) ? feedback : nil },
                trigger: trigger))
    }

    func sensoryFeedback<Trigger: Equatable>(
        trigger: Trigger, feedback: @escaping (Trigger, Trigger) -> SensoryFeedback?
    ) -> some View {
        modifier(SensoryFeedbackModifier(feedback: feedback, trigger: trigger))
    }
}

private struct SensoryFeedbackModifier<Trigger: Equatable>: ViewModifier {
    let feedback: (Trigger, Trigger) -> SensoryFeedback?
    let trigger: Trigger
    @State private var old: Trigger?

    func body(content: Content) -> some View {
        content
            .onAppear { old = trigger }
            .onChange(of: trigger) { new in
                if let old { feedback(old, new)?.play() }
                old = new
            }
    }
}

// MARK: - Small visual modifiers that degrade to nothing

struct ContentTransition {
    static var interpolate: ContentTransition { ContentTransition() }
    static var opacity: ContentTransition { ContentTransition() }
    static func numericText(countsDown: Bool = false) -> ContentTransition { ContentTransition() }
}

struct SymbolEffect {
    static var pulse: SymbolEffect { SymbolEffect() }
}

struct PresentationDetent: Hashable {
    static var medium: PresentationDetent { PresentationDetent() }
    static var large: PresentationDetent { PresentationDetent() }
}

struct ScrollPosition: Equatable {
    var point: CGPoint?
    init(point: CGPoint? = nil) { self.point = point }
}

struct ScrollGeometry {
    var contentOffset: CGPoint = .zero
    var containerSize: CGSize = .zero
    var contentSize: CGSize = .zero
}

enum ScrollIndicatorVisibility { case hidden, visible, automatic }
enum ScrollBounceBehavior { case automatic, always, basedOnSize }
enum ContentMarginPlacement { case scrollContent, scrollIndicators }

struct NavigationTransition {
    static func zoom<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID)
        -> NavigationTransition
    { NavigationTransition() }
}

extension View {
    func contentTransition(_ transition: ContentTransition) -> some View { self }
    /// View.tracking is iOS 16 (Text.tracking is older and still used where it applies).
    func tracking(_ value: CGFloat) -> some View { self }

    /// scrollContentBackground(.hidden) is iOS 16; on iOS 15 the editor's own
    /// background is cleared through the appearance proxy.
    func scrollContentBackgroundHidden() -> some View {
        onAppear { UITextView.appearance().backgroundColor = .clear }
    }
    func symbolEffect(_ effect: SymbolEffect, isActive: Bool = true) -> some View { self }
    func presentationDetents(_ detents: Set<PresentationDetent>) -> some View { self }
    func scrollPosition(_ position: Binding<ScrollPosition>) -> some View { self }
    func scrollDisabled(_ disabled: Bool) -> some View { self }
    func scrollIndicators(_ visibility: ScrollIndicatorVisibility) -> some View { self }
    func scrollBounceBehavior(_ behavior: ScrollBounceBehavior) -> some View { self }
    func navigationTransition(_ transition: NavigationTransition) -> some View { self }

    func matchedTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID)
        -> some View
    { self }

    func contentMargins(
        _ edges: Edge.Set, _ length: CGFloat, for placement: ContentMarginPlacement
    ) -> some View { self }

    /// Scroll geometry is not tracked on iOS 15: the score's edge fades and fold stay
    /// at rest, and its caption assumes the row is unscrolled.
    func onScrollGeometryChange<Value: Equatable>(
        for type: Value.Type, of transform: @escaping (ScrollGeometry) -> Value,
        action: @escaping (Value, Value) -> Void
    ) -> some View { self }

    func onScrollVisibilityChange(
        threshold: Double, action: @escaping (Bool) -> Void
    ) -> some View {
        onAppear { action(true) }
    }
}

// MARK: - onGeometryChange (iOS 18) via preferences

private struct GeometryPreferenceKey<Value: Equatable>: PreferenceKey {
    static var defaultValue: Value? { nil }
    static func reduce(value: inout Value?, nextValue: () -> Value?) {
        value = nextValue() ?? value
    }
}

extension View {
    func onGeometryChange<Value: Equatable>(
        for type: Value.Type, of transform: @escaping (GeometryProxy) -> Value,
        action: @escaping (Value) -> Void
    ) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(
                    key: GeometryPreferenceKey<Value>.self, value: transform(proxy))
            }
        }
        .onPreferenceChange(GeometryPreferenceKey<Value>.self) { value in
            if let value { action(value) }
        }
    }
}

// MARK: - toolbarVisibility (iOS 18)

enum ToolbarVisibility { case hidden, visible, automatic }
enum ToolbarPlacement { case navigationBar, tabBar, bottomBar }

extension View {
    @ViewBuilder
    func toolbarVisibility(_ visibility: ToolbarVisibility, for placement: ToolbarPlacement)
        -> some View
    {
        switch placement {
        case .navigationBar:
            navigationBarHidden(visibility == .hidden)
        case .tabBar:
            modifier(TabBarVisibilityModifier(hidden: visibility == .hidden))
        case .bottomBar:
            self
        }
    }
}

private struct TabBarVisibilityModifier: ViewModifier {
    let hidden: Bool

    func body(content: Content) -> some View {
        content
            .onAppear { setTabBar(hidden: hidden) }
            .onDisappear { setTabBar(hidden: false) }
    }

    private func setTabBar(hidden: Bool) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                window.rootViewController?.tabBarController?.tabBar.isHidden = hidden
                findTabBar(in: window.rootViewController)?.isHidden = hidden
            }
        }
    }

    private func findTabBar(in controller: UIViewController?) -> UITabBar? {
        guard let controller else { return nil }
        if let tab = controller as? UITabBarController { return tab.tabBar }
        for child in controller.children {
            if let bar = findTabBar(in: child) { return bar }
        }
        return nil
    }
}

// MARK: - ContentUnavailableView (iOS 17) and LabeledContent (iOS 16)

struct ContentUnavailableView<Label: View, Description: View, Actions: View>: View {
    @ViewBuilder let label: Label
    @ViewBuilder let description: Description
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 16) {
            label
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
            description
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            actions
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LabeledContent: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }
}

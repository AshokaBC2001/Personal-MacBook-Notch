import SwiftUI

/// The macOS 27 SDK resolves `@State` to a SwiftUI macro whose plugin ships
/// only with Xcode. This alias uses the classic property wrapper so the app
/// builds with just the Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>

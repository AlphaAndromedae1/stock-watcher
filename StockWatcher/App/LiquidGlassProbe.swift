import SwiftUI
import LiquidGlass

// Throwaway compile probe for the LiquidGlass package. Exercises the native
// path (iOS 26 SDK) and the forced custom renderer. Not used by the app.
struct LiquidGlassProbe: View {
    var body: some View {
        VStack {
            Text("Native")
                .padding()
                .liquidGlass(shape: .roundedRect(cornerRadius: 16))
            Text("Custom")
                .padding()
                .liquidGlass(shape: .roundedRect(cornerRadius: 16), tint: .blue)
                .forceToCustomLiquidGlass()
        }
    }
}

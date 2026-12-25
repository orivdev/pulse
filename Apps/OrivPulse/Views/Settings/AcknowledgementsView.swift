import PulseDesign
import SwiftUI

/// Licences of the third-party code in Pulse (`Resources/Acknowledgements.txt`).
struct AcknowledgementsView: View {
    @Environment(\.dismiss) private var dismiss

    private var text: String {
        guard let url = Bundle.main.url(forResource: "Acknowledgements", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "Unavailable." }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PulseSpacing.medium) {
            Text("Acknowledgements").font(PulseType.title)
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(PulseSpacing.xl)
        .frame(width: 560, height: 460)
    }
}

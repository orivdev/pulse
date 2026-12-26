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
            SectionHeader("Acknowledgements", subtitle: "Third-party software included in Oriv Pulse")
            ScrollView {
                Text(text)
                    .font(PulseType.mono)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(PulseSpacing.medium)
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: PulseRadius.tile, style: .continuous).strokeBorder(.separator, lineWidth: PulseOutline.hairline) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(PulseSpacing.xl)
        .frame(width: 560, height: 460)
    }
}

import SwiftUI
import NimbleViews

struct AboutView: View {
	var body: some View {
		NBList(.localized("About")) {
			Section {
				VStack(spacing: 10) {
					FRAppIconView(size: 72)
					Text("signly")
						.font(.largeTitle)
						.bold()
						.foregroundStyle(Color.accentColor)
					HStack(spacing: 4) {
						Text(.localized("Version"))
						Text(Bundle.main.version)
					}
					.font(.footnote)
					.foregroundStyle(.secondary)
				}
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())
		}
	}
}

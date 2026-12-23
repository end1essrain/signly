//
//  TabEnum.swift
//  signly
//

import SwiftUI
import NimbleViews

enum TabEnum: String, CaseIterable, Hashable {
	case files
	case sources
	case library
	case settings
	case certificates

	var title: String {
		switch self {
		case .files: return .localized("文件")
		case .sources: return .localized("软件源")
		case .library: return .localized("签名")
		case .settings: return .localized("设置")
		case .certificates: return .localized("证书")
		}
	}

	var icon: String {
		switch self {
		case .files: return "folder"
		case .sources: return "square.stack.3d.up"
		case .library: return "pencil.circle.fill"
		case .settings: return "pencil.circle.fill"
		case .certificates: return "person.text.rectangle"
		}
	}

	@ViewBuilder
	static func view(for tab: TabEnum) -> some View {
		switch tab {
		case .files: FilesView()
		case .sources: SourcesView()
		case .library: LibraryView()
		case .settings: SettingsView()
		case .certificates: NBNavigationView(.localized("Certificates")) { CertificatesView() }
		}
	}

	static var defaultTabs: [TabEnum] {
		[.files, .sources, .library, .settings]
	}

	static var customizableTabs: [TabEnum] {
		[.certificates]
	}
}

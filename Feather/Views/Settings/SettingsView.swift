//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import NimbleViews
import UIKit
import Darwin
import IDeviceSwift

// MARK: - View
struct SettingsView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@AppStorage("signingDeviceUDID") private var _deviceUDID: String = ""
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	private var selectedCertificate: CertificatePair? {
		guard
			_storedSelectedCert >= 0,
			_storedSelectedCert < _certificates.count
		else {
			return nil
		}
		return _certificates[_storedSelectedCert]
	}

    
    
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Settings")) {
			Form {
				NBSection("设备 UDID") {
					TextField("输入或粘贴 UDID", text: $_deviceUDID).textInputAutocapitalization(.characters).autocorrectionDisabled()
					HStack(spacing: 8) {
						Button { UIApplication.open(URL(string: "https://p12.iggos.cn/udid.mobileconfig")!) } label: {
							Text("获取 UDID").font(.system(size: 13, weight: .bold)).frame(minWidth: 92).padding(.horizontal, 10).padding(.vertical, 7)
						}.buttonStyle(.plain).foregroundStyle(.white).background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10))
						Button { _deviceUDID = UIPasteboard.general.string ?? _deviceUDID } label: {
							Text("粘贴").font(.system(size: 13, weight: .bold)).frame(minWidth: 64).padding(.horizontal, 10).padding(.vertical, 7)
						}.buttonStyle(.plain).foregroundStyle(Color.accentColor).background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
						Spacer(minLength: 0)
					}.frame(maxWidth: .infinity, alignment: .leading)
				}
				
                
				Section {
					NavigationLink(destination: AppearanceView()) {
						Label(.localized("Appearance"), systemImage: "paintbrush")
					}
				}
                
				NBSection(.localized("Certificates")) {
                    
					if let cert = selectedCertificate {
						CertificatesCellView(cert: cert)
					} else {
						Text(.localized("No Certificate"))
							.font(.footnote)
							.foregroundColor(.disabled())
					}
					NavigationLink(destination: CertificatesView()) {
						Label(.localized("Certificates"), systemImage: "checkmark.seal")
					}
                 
				} footer: {
					Text(.localized("Add and manage certificates used for signing applications."))
				}
                
				NBSection(.localized("Features")) {
					NavigationLink(destination: ConfigurationView()) {
						Label("签名配置", systemImage: "pencil.circle")
					}
					NavigationLink(destination: InstallationView()) {
						Label(.localized("Installation"), systemImage: "arrow.down.circle")
					}
				} footer: {
					Text(.localized("Configure signing behavior and installation options."))
				}
                
				Section {
					NavigationLink(destination: ResetView()) {
						Label(.localized("Reset"), systemImage: "trash")
					}
				} footer: {
					Text(.localized("Reset the applications sources, certificates, apps, and general contents."))
				}

				Section { NavigationLink(destination: AboutView()) { Label("关于", systemImage: "info.circle") } }
			}
		}
	}
}


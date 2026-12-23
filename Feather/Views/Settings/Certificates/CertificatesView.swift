//
//  CertificatesView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import Foundation
import NimbleViews

// MARK: - View
struct CertificatesView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	
	@State private var _isAddingPresenting = false
	@State private var _isFetchingRemote = false
	@State private var _remoteItems: [(name: String, p12: Data, provision: Data, password: String)] = []
	@State private var _remoteError: String?
	@State private var _isRenamingPresenting = false
	@State private var _isSelectedInfoPresenting: CertificatePair?
	@State private var _certToRename: CertificatePair?
	@State private var _newNickname: String = ""

	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	//
	private var _bindingSelectedCert: Binding<Int>?
	private var _selectedCertBinding: Binding<Int> {
		_bindingSelectedCert ?? $_storedSelectedCert
	}
	
	init(selectedCert: Binding<Int>? = nil) {
		self._bindingSelectedCert = selectedCert
	}
	
	// MARK: Body
	var body: some View {
		NBGrid {
			ForEach(Array(_certificates.enumerated()), id: \.element.uuid) { index, cert in
				_cellButton(for: cert, at: index)
			}
		}
		.navigationTitle(.localized("Certificates"))
		.overlay {
			if _certificates.isEmpty {
				if #available(iOS 17, *) {
					ContentUnavailableView {
						Label(.localized("No Certificates"), systemImage: "questionmark.folder.fill")
					} description: {
						Text(.localized("Get started signing by importing your first certificate."))
					} actions: {
						Button {
							_isAddingPresenting = true
						} label: {
							NBButton(.localized("Import"), style: .text)
						}
					}
				}
			}
		}
		.toolbar {
			if _bindingSelectedCert == nil {
				Menu {
					Button("本地导入", systemImage: "key.horizontal") { _isAddingPresenting = true }
					Button("远程获取证书", systemImage: "icloud.and.arrow.down") { Task { await _fetchRemoteCertificates() } }
						.disabled(_isFetchingRemote)
				} label: {
					Image(systemName: "plus").font(.system(size: 18, weight: .bold))
				}
			}
		}
		.sheet(item: $_isSelectedInfoPresenting) { cert in
			CertificatesInfoView(cert: cert)
		}
		.sheet(isPresented: $_isAddingPresenting) {
			CertificatesAddView()
				.presentationDetents([.medium])
		}
		.confirmationDialog("选择要导入的证书", isPresented: Binding(get: { !_remoteItems.isEmpty }, set: { if !$0 { _remoteItems = [] } })) {
			ForEach(_remoteItems.indices, id: \.self) { index in
				Button(_remoteItems[index].name) { let item = _remoteItems[index]; _remoteItems = []; Task { await _importRemote(item) } }
			}
			if _remoteItems.count > 1 { Button("全部导入") { let items = _remoteItems; _remoteItems = []; Task { for item in items { await _importRemote(item) } } } }
			Button("取消", role: .cancel) { _remoteItems = [] }
		} message: {
			Text("检测到两个账号均有证书\n请选择要导入的证书\n两个账号的证书相互独立")
		}
		.alert("远程获取失败", isPresented: Binding(get: { _remoteError != nil }, set: { if !$0 { _remoteError = nil } })) {
			Button("好", role: .cancel) { _remoteError = nil }
		} message: { Text(_remoteError ?? "") }
		.alert(.localized("Change Nickname"), isPresented: $_isRenamingPresenting, presenting: _certToRename) { cert in
			TextField(.localized("Nickname"), text: $_newNickname)
			Button(.localized("Cancel"), role: .cancel) { }
			Button(.localized("OK")) {
				cert.nickname = _newNickname.isEmpty ? nil : _newNickname
				Storage.shared.saveContext()
			}
		}
	}
}

// MARK: - View extension
extension CertificatesView {
	@ViewBuilder
	private func _cellButton(for cert: CertificatePair, at index: Int) -> some View {
		let cornerRadius = {
			if #available(iOS 26.0, *) {
				28.0
			} else {
				10.5
			}
		}()
		
		Button {
			_selectedCertBinding.wrappedValue = index
		} label: {
			CertificatesCellView(
				cert: cert
			)
			.padding()
			.background(
				RoundedRectangle(cornerRadius: cornerRadius)
					.fill(Color(uiColor: .quaternarySystemFill))
			)
			.overlay(
				RoundedRectangle(cornerRadius: cornerRadius)
					.strokeBorder(
						_selectedCertBinding.wrappedValue == index ? Color.accentColor : Color.clear,
						lineWidth: 2
					)
			)
			.contextMenu {
				_contextActions(for: cert)
				if cert.isDefault != true {
					Divider()
					_actions(for: cert)
				}
			}
			.transaction {
				$0.animation = nil
			}
		}
		.buttonStyle(.plain)
	}
	
	@ViewBuilder
	private func _actions(for cert: CertificatePair) -> some View {
		Button(.localized("Delete"), systemImage: "trash", role: .destructive) {
			Storage.shared.deleteCertificate(for: cert)
		}
	}
	
	@ViewBuilder
	private func _contextActions(for cert: CertificatePair) -> some View {
		Button(.localized("Get Info"), systemImage: "info.circle") {
			_isSelectedInfoPresenting = cert
		}
		Button(.localized("Change Nickname"), systemImage: "pencil") {
			_newNickname = cert.nickname ?? ""
			_certToRename = cert
			_isRenamingPresenting = true
		}
		Divider()
		Button(.localized("Check Revokage"), systemImage: "person.text.rectangle") {
			Storage.shared.revokagedCertificate(for: cert)
		}
	}
}

extension CertificatesView {
	private func _fetchRemoteCertificates() async {
		guard !_isFetchingRemote else { return }
		_isFetchingRemote = true
		defer { _isFetchingRemote = false }
		let udid = UserDefaults.standard.string(forKey: "signingDeviceUDID") ?? ""
		guard !udid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { _remoteError = "请先在设置中填写设备 UDID。"; return }
		do {
			let url = URL(string: "https://cert-api-proxy.hongchadaren.workers.dev/")!
			var request = URLRequest(url: url)
			request.httpMethod = "POST"
			request.timeoutInterval = 60
			request.setValue("application/json", forHTTPHeaderField: "Content-Type")
			request.httpBody = try JSONSerialization.data(withJSONObject: ["udid": udid])
			let (data, response) = try await URLSession.shared.data(for: request)
			guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
				let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
				let payload = json["data"] as? [String: Any], let accounts = payload["accounts"] as? [[String: Any]], (json["code"] as? Int ?? (json["code"] as? NSNumber)?.intValue ?? 1) == 1 else {
				throw NSError(domain: "SignlyRemote", code: 1, userInfo: [NSLocalizedDescriptionKey: "代理响应无效或请求失败。"])
			}
			var found: [(name: String, p12: Data, provision: Data, password: String)] = []
			for (accountIndex, account) in accounts.enumerated() where (account["available"] as? Bool) == true {
				guard let cert = account["certificate"] as? [String: Any],
					let p12String = cert["p12"] as? String, let p12 = Data(base64Encoded: p12String),
					let profileString = cert["mobileprovision"] as? String, let profile = Data(base64Encoded: profileString) else { continue }
				let name = "账号\(accountIndex + 1)"
				if let state = cert["state"] as? Bool, !state { continue }
				if let status = cert["status"] as? String, status != "normal" { continue }
				found.append((name, p12, profile, (cert["p12_password"] as? String) ?? "1"))
			}
			guard !found.isEmpty else { throw NSError(domain: "SignlyRemote", code: 2, userInfo: [NSLocalizedDescriptionKey: "两个账号都没有可用证书。"]) }
			if found.count == 1 { await _importRemote(found[0]) } else { _remoteItems = found }
		} catch { _remoteError = error.localizedDescription }
	}
	private func _importRemote(_ item: (name: String, p12: Data, provision: Data, password: String)) async {
		let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
		let p12URL = dir.appendingPathComponent("remote.p12")
		let provisionURL = dir.appendingPathComponent("remote.mobileprovision")
		do {
			try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
			try item.p12.write(to: p12URL)
			try item.provision.write(to: provisionURL)
			guard FR.checkPasswordForCertificate(for: p12URL, with: item.password, using: provisionURL) else {
				throw NSError(domain: "SignlyRemote", code: 3, userInfo: [NSLocalizedDescriptionKey: "远程证书密码验证失败：\\(item.name)"])
			}
			let handler = CertificateFileHandler(key: p12URL, provision: provisionURL, password: item.password, nickname: item.name, isDefault: false)
			try await handler.copy()
			try await handler.addToDatabase()
			try? FileManager.default.removeItem(at: dir)
		} catch { _remoteError = error.localizedDescription; try? FileManager.default.removeItem(at: dir) }
	}
}

//
//  CertificatesView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct CertificatesView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	
	@State private var _isAddingPresenting = false
	@State private var _isRenamingPresenting = false
	@State private var _isSelectedInfoPresenting: CertificatePair?
	@State private var _certToRename: CertificatePair?
	@State private var _newNickname: String = ""
	@State private var _checkMessage: String?
	@State private var _isCheckingAll = false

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
		ScrollView {
			VStack(spacing: 14) {
				ForEach(Array(_certificates.enumerated()), id: \.element.uuid) { index, cert in
					_cellButton(for: cert, at: index)
				}
			}
			.frame(maxWidth: .infinity)
			.padding()
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
		.navigationTitle("证书管理")
		.alert("吊销查询", isPresented: Binding(get: { _checkMessage != nil }, set: { if !$0 { _checkMessage = nil } })) {
			Button("好", role: .cancel) {}
		} message: {
			Text(_checkMessage ?? "")
		}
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
			if !_certificates.isEmpty {
				ToolbarItem(placement: .topBarTrailing) {
					Button {
						_checkAll()
					} label: {
						if _isCheckingAll { ProgressView() } else { Text("全部检查") }
					}
					.disabled(_isCheckingAll)
				}
			}
			if _bindingSelectedCert == nil {
				NBToolbarButton(
					systemImage: "plus",
					style: .icon,
					placement: .topBarTrailing
				) {
					_isAddingPresenting = true
				}
			}
		}
		.sheet(item: $_isSelectedInfoPresenting) { cert in
			CertificatesInfoView(cert: cert)
		}
		.sheet(isPresented: $_isAddingPresenting) {
			CertificatesAddView()
				.presentationDetents([.large])
		}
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
	private func _checkAll() {
		_isCheckingAll = true
		let certs = Array(_certificates)
		var good = 0, revoked = 0, failed = 0, done = 0
		for cert in certs {
			Storage.shared.checkRevocation(for: cert) { r in
				switch r { case .good: good += 1; case .revoked: revoked += 1; case .unknown: failed += 1 }
				done += 1
				if done == certs.count {
					_isCheckingAll = false
					var msg = "正常 \(good) 张，已吊销 \(revoked) 张"
					if failed > 0 { msg += "，查询失败 \(failed) 张" }
					_checkMessage = msg
				}
			}
		}
	}
	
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
			EnSignCertRow(cert: cert, selected: _selectedCertBinding.wrappedValue == index)
			.padding(.horizontal, 18)
			.padding(.vertical, 12)
			.background(
				RoundedRectangle(cornerRadius: cornerRadius)
					.fill(Color(uiColor: .secondarySystemGroupedBackground))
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
		Button("查询吊销状态", systemImage: "checkmark.shield") {
			Storage.shared.checkRevocation(for: cert) { result in
				let name = cert.nickname ?? Storage.shared.getProvisionFileDecoded(for: cert)?.Name ?? "证书"
				switch result {
				case .good: _checkMessage = "\(name)\n状态正常，未被吊销。"
				case .revoked: _checkMessage = "\(name)\n已被苹果吊销，用它签的应用将无法打开。"
				case .unknown: _checkMessage = "\(name)\n查询失败，请检查网络后重试。"
				}
			}
		}
	}
}

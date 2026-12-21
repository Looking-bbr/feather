//
//  CertificatesAddView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews
import UniformTypeIdentifiers

// MARK: - View
struct CertificatesAddView: View {
	@Environment(\.dismiss) private var dismiss
	
	@State private var _p12URL: URL? = nil
	@State private var _provisionURL: URL? = nil
	@State private var _p12Password: String = ""
	@State private var _certificateName: String = ""
	
	@State private var _isImportingP12Presenting = false
	@State private var _isImportingMobileProvisionPresenting = false
	@State private var _isImportingArchive = false
	@State private var _archiveSets: [CertArchiveExtractor.CertSet] = []
	@State private var _isChoosingSet = false
	@State private var _archiveError: String?
	
	var saveButtonDisabled: Bool {
		_p12URL == nil || _provisionURL == nil
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("New Certificate"), displayMode: .inline) {
			Form {
				Section {
					Button {
						_isImportingArchive = true
					} label: {
						Label("从压缩包导入", systemImage: "doc.zipper")
					}
				} footer: {
					Text("支持 zip、rar、7z、tar、gz、bz2、xz，自动找出 .p12、.mobileprovision 和密码 txt。")
				}
				NBSection(.localized("Files")) {
					_importButton(.localized("Import Certificate File"), file: _p12URL) {
						_isImportingP12Presenting = true
					}
					#if targetEnvironment(macCatalyst)
					.fileImporter(
						isPresented: $_isImportingP12Presenting,
						allowedContentTypes: [.p12]
					) { result in
						guard let url = try? result.get() else { return }
						_p12URL = url
					}
					#endif
					_importButton(.localized("Import Provisioning File"), file: _provisionURL) {
						_isImportingMobileProvisionPresenting = true
					}
					#if targetEnvironment(macCatalyst)
					.fileImporter(
						isPresented: $_isImportingMobileProvisionPresenting,
						allowedContentTypes: [.mobileProvision]
					) { result in
						guard let url = try? result.get() else { return }
						_provisionURL = url
					}
					#endif
				}
				NBSection(.localized("Password")) {
					SecureField(.localized("Enter Password"), text: $_p12Password)
				} footer: {
					Text(.localized("Enter the password associated with the private key. Leave it blank if theres no password required."))
				}
				
				Section {
					TextField(.localized("Nickname (Optional)"), text: $_certificateName)
				}
			}
			.toolbar {
				NBToolbarButton(role: .cancel)
				
				NBToolbarButton(
					.localized("Save"),
					style: .text,
					placement: .confirmationAction,
					isDisabled: saveButtonDisabled
				) {
					_saveCertificate()
				}
			}
			.fileImporter(isPresented: $_isImportingArchive, allowedContentTypes: [.item]) { result in
				guard case .success(let url) = result else { return }
				let access = url.startAccessingSecurityScopedResource()
				defer { if access { url.stopAccessingSecurityScopedResource() } }
				do {
					let sets = try CertArchiveExtractor.extract(url)
					if sets.count == 1 {
						_apply(sets[0])
					} else {
						_archiveSets = sets
						_isChoosingSet = true
					}
				} catch {
					_archiveError = error.localizedDescription
				}
			}
			.confirmationDialog("选择要导入的证书", isPresented: $_isChoosingSet, titleVisibility: .visible) {
				ForEach(_archiveSets) { set in
					Button(set.folder) { _apply(set) }
				}
				Button("取消", role: .cancel) {}
			}
			.alert("导入失败", isPresented: Binding(get: { _archiveError != nil }, set: { if !$0 { _archiveError = nil } })) {
				Button("好", role: .cancel) {}
			} message: {
				Text(_archiveError ?? "")
			}
			#if !targetEnvironment(macCatalyst)
			.sheet(isPresented: $_isImportingP12Presenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.p12],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self._p12URL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
			.sheet(isPresented: $_isImportingMobileProvisionPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.mobileProvision],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self._provisionURL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
			#endif
		}
	}
}

// MARK: - Extension: View
extension CertificatesAddView {
	@ViewBuilder
	private func _importButton(
		_ title: String,
		file: URL?,
		action: @escaping () -> Void
	) -> some View {
		Button(title) {
			action()
		}
		.foregroundColor(file == nil ? .accentColor : .disabled())
		.disabled(file != nil)
		.animation(.easeInOut(duration: 0.3), value: file != nil)
	}
}

// MARK: - Extension: View (import)
extension CertificatesAddView {
	private func _apply(_ set: CertArchiveExtractor.CertSet) {
		_p12URL = set.p12
		_provisionURL = set.provision
		if let pw = set.password, FR.checkPasswordForCertificate(for: set.p12, with: pw, using: set.provision) {
			_p12Password = pw
		} else if FR.checkPasswordForCertificate(for: set.p12, with: "", using: set.provision) {
			_p12Password = ""
		}
	}
	
	private func _saveCertificate() {
		guard
			let p12URL = _p12URL,
			let provisionURL = _provisionURL,
			FR.checkPasswordForCertificate(for: p12URL, with: _p12Password, using: provisionURL)
		else {
			UIAlertController.showAlertWithOk(
				title: .localized("Bad Password"),
				message: .localized("Please check the password and try again.")
			)
			return
		}
		
		FR.handleCertificateFiles(
			p12URL: p12URL,
			provisionURL: provisionURL,
			p12Password: _p12Password,
			certificateName: _certificateName
		) { _ in
			dismiss()
		}
	}
}


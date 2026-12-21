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
	@State private var _currentIcon: String? = UIApplication.shared.alternateIconName
	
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

    
	private let _donationsUrl = "https://github.com/sponsors/claration"
	private let _githubUrl = "https://github.com/claration/Feather"
    
	// MARK: Body
	var body: some View {
		NBNavigationView("设置") {
			Form {
				Section {
					NavigationLink(destination: CertificatesView()) {
						Label("证书管理", systemImage: "checkmark.seal")
					}
				}
				
				Section {
					NavigationLink(destination: LanguageSettingsView()) {
						HStack {
							Label("语言配置", systemImage: "globe")
							Spacer()
							Text(LanguageSettingsView.currentName())
								.foregroundColor(.secondary)
						}
					}
					NavigationLink(destination: AppearanceView()) {
						Label("主题设置", systemImage: "paintbrush")
					}
					NavigationLink(destination: AppIconView(currentIcon: $_currentIcon)) {
						Label("应用图标", systemImage: "app.badge")
					}
					NavigationLink(destination: StorageSettingsView()) {
						Label("存储空间", systemImage: "internaldrive")
					}
				} header: {
					Text("一般")
				}
				
				Section {
					NavigationLink(destination: ConfigurationView()) {
						Label("签名默认配置", systemImage: "signature")
					}
					NavigationLink(destination: ArchiveView()) {
						Label("存档与压缩", systemImage: "archivebox")
					}
					NavigationLink(destination: LogsView()) {
						Label("运行日志", systemImage: "apple.terminal")
					}
					NavigationLink(destination: InstallationView()) {
						Label("安装服务器", systemImage: "arrow.down.circle")
					}
				} header: {
					Text("高级选项")
				}
				
				Section {
					NavigationLink(destination: ResetView()) {
						Label {
							Text("重置").foregroundColor(.red)
						} icon: {
							Image(systemName: "trash").foregroundColor(.red)
						}
					}
				} footer: {
					VStack(spacing: 6) {
						Text("重置应用的软件源、证书、已签名应用及所有通用数据。")
							.frame(maxWidth: .infinity, alignment: .leading)
						Text("版本 \(Bundle.main.version)")
							.padding(.top, 24)
						if let cert = selectedCertificate {
							Text(cert.nickname ?? Storage.shared.getProvisionFileDecoded(for: cert)?.Name ?? "")
						}
					}
					.font(.footnote)
				}
			}
		}
	}
}

// MARK: - View extension
extension SettingsView {
	@ViewBuilder
	private func _feedback() -> some View {
		Section {
			NavigationLink(destination: AboutView()) {
				Label {
					Text(verbatim: .localized("About %@", arguments: Bundle.main.name))
				} icon: {
					FRAppIconView(size: 23)
				}
			}
            
			Button(.localized("Submit Feedback"), systemImage: "safari") {
				UIApplication.open(URL(string: "\(_githubUrl)/issues/new/choose")!)
			}
			Button(.localized("GitHub Repository"), systemImage: "safari") {
				UIApplication.open(_githubUrl)
			}
		} footer: {
			Text(.localized("If any issues occur within the app please report it via the GitHub repository. When submitting an issue, make sure to submit detailed information."))
		}
	}
    
	@ViewBuilder
	private func _directories() -> some View {
		NBSection(.localized("Misc")) {
			Button(.localized("Open Documents"), systemImage: "folder") {
				UIApplication.open(URL.documentsDirectory.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Archives"), systemImage: "folder") {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Certificates"), systemImage: "folder") {
				UIApplication.open(FileManager.default.certificates.toSharedDocumentsURL()!)
			}
		} footer: {
			Text(.localized("All of the apps files are contained in the documents directory, here are some quick links to these."))
		}
	}
}

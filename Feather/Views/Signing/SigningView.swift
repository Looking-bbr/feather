//
//  SigningView.swift
//  Feather
//
//  Created by samara on 14.04.2025.
//

import SwiftUI
import PhotosUI
import NimbleViews
import Zsign
import NimbleExtensions

// MARK: - View
struct SigningView: View {
	@Environment(\.dismiss) var dismiss
	@StateObject private var _optionsManager = OptionsManager.shared
	
	@State private var _temporaryOptions: Options = OptionsManager.shared.options
	@State private var _temporaryCertificate: Int
	@State private var _isAltPickerPresenting = false
	@State private var _isFilePickerPresenting = false
	@State private var _isImagePickerPresenting = false
	@State private var _isSigning = false
	@State private var _selectedPhoto: PhotosPickerItem? = nil
	@State var appIcon: UIImage?
	@State private var _outputFileName: String = ""
	@State private var _isEditingFileName = false
	@State private var _exportTIPA = false
	@State private var _mainDylibCount = 0
	@State private var _signSession: SignSession?
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var certificates: FetchedResults<CertificatePair>
	
	private func _selectedCert() -> CertificatePair? {
		guard certificates.indices.contains(_temporaryCertificate) else { return nil }
		return certificates[_temporaryCertificate]
	}
	
	var app: AppInfoPresentable
	
	init(app: AppInfoPresentable) {
		self.app = app
		let storedCert = UserDefaults.standard.integer(forKey: "feather.selectedCert")
		__temporaryCertificate = State(initialValue: storedCert)
	}
		
	// MARK: Body
	var body: some View {
		NBNavigationView(app.name ?? "", displayMode: .inline) {
			Form {
				_customizationOptions(for: app)
				_cert()
				_modifyApp(for: app)
				_quickSettings()
				_advancedAndDylibs(for: app)
				
				// horrible
				Rectangle()
					.foregroundStyle(.clear)
					.frame(height: 30)
					.listRowBackground(EmptyView())
			}
			.overlay {
				VStack(spacing: 0) {
					Spacer()
					NBVariableBlurView()
						.frame(height: UIDevice.current.userInterfaceIdiom == .pad ? 60 : 80)
						.rotationEffect(.degrees(180))
						.overlay {
							Button {
								_start()
							} label: {
								NBSheetButton(title: "开始签名", style: .prominent)
									.padding()
							}
							.buttonStyle(.plain)
							.offset(y: UIDevice.current.userInterfaceIdiom == .pad ? -20 : -40)
						}
				}
				.ignoresSafeArea(edges: .bottom)
			}

			.toolbar {
				NBToolbarButton(role: .dismiss)
				NBToolbarButton(
					"重置",
					style: .text,
					placement: .topBarTrailing
				) {
					_temporaryOptions = OptionsManager.shared.options
					appIcon = nil
				}
			}
			.sheet(isPresented: $_isAltPickerPresenting) { SigningAlternativeIconView(app: app, appIcon: $appIcon, isModifing: .constant(true)) }
			.sheet(isPresented: $_isFilePickerPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes:  [.image],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self.appIcon = UIImage.fromFile(selectedFileURL)?.resizeToSquare()
					}
				)
				.ignoresSafeArea()
			}
			.photosPicker(isPresented: $_isImagePickerPresenting, selection: $_selectedPhoto)
			.onChange(of: _selectedPhoto) { newValue in
				guard let newValue else { return }
				
				Task {
					if let data = try? await newValue.loadTransferable(type: Data.self),
					   let image = UIImage(data: data)?.resizeToSquare() {
						appIcon = image
					}
				}
			}
			.disabled(_isSigning)
			.animation(.smooth, value: _isSigning)
		}
		.fullScreenCover(item: $_signSession) { session in
			SigningProgressView(
				session: session,
				autoInstall: _temporaryOptions.post_installAppAfterSigned,
				onClose: {
					let succeeded = session.status == .success
					_signSession = nil
					_isSigning = false
					if succeeded {
						DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { dismiss() }
					}
				},
				onInstall: {
					_signSession = nil
					_isSigning = false
					DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
						dismiss()
						DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
							NotificationCenter.default.post(name: Notification.Name("Feather.installApp"), object: nil)
						}
					}
				}
			)
		}
		.onAppear {
			if _outputFileName.isEmpty { _outputFileName = _defaultFileName() }
			_loadMainDylibCount()
			// ppq protection
			if
				_optionsManager.options.ppqProtection,
				let identifier = app.identifier,
				let cert = _selectedCert(),
				cert.ppQCheck
			{
				_temporaryOptions.appIdentifier = "\(identifier).\(_optionsManager.options.ppqString)"
			}
			
			if
				let currentBundleId = app.identifier,
				let newBundleId = _temporaryOptions.identifiers[currentBundleId]
			{
				_temporaryOptions.appIdentifier = newBundleId
			}
			
			if
				let currentName = app.name,
				let newName = _temporaryOptions.displayNames[currentName]
			{
				_temporaryOptions.appName = newName
			}
		}
	}
}

// MARK: - Extension: View
extension SigningView {
	@ViewBuilder
	private func _customizationOptions(for app: AppInfoPresentable) -> some View {
		Section {
			Menu {
				Button(.localized("Select Alternative Icon"), systemImage: "app.dashed") { _isAltPickerPresenting = true }
				Button(.localized("Choose from Files"), systemImage: "folder") { _isFilePickerPresenting = true }
				Button(.localized("Choose from Photos"), systemImage: "photo") { _isImagePickerPresenting = true }
			} label: {
				HStack(spacing: 14) {
					if let icon = appIcon {
						Image(uiImage: icon)
							.appIconStyle()
					} else {
						FRAppIconView(app: app, size: 56)
					}
					VStack(alignment: .leading, spacing: 4) {
						Text("应用图标").foregroundColor(.primary)
						Text("点按自定义").font(.subheadline).foregroundColor(.secondary)
					}
					Spacer()
					Image(systemName: "chevron.up.chevron.down")
						.foregroundColor(.secondary)
				}
			}
			
			_infoCell("名称", desc: _temporaryOptions.appName ?? app.name) {
				SigningPropertiesView(
					title: "名称",
					initialValue: _temporaryOptions.appName ?? (app.name ?? ""),
					bindingValue: $_temporaryOptions.appName
				)
			}
			_infoCell("标识符", desc: _temporaryOptions.appIdentifier ?? app.identifier) {
				SigningPropertiesView(
					title: "标识符",
					initialValue: _temporaryOptions.appIdentifier ?? (app.identifier ?? ""),
					bindingValue: $_temporaryOptions.appIdentifier
				)
			}
			_infoCell("版本", desc: _temporaryOptions.appVersion ?? app.version) {
				SigningPropertiesView(
					title: "版本",
					initialValue: _temporaryOptions.appVersion ?? (app.version ?? ""),
					bindingValue: $_temporaryOptions.appVersion
				)
			}
			
			VStack(alignment: .leading, spacing: 12) {
				HStack {
					VStack(alignment: .leading, spacing: 4) {
						Text("输出文件名").font(.footnote).foregroundColor(.secondary)
						if _isEditingFileName {
							TextField("文件名", text: $_outputFileName)
								.font(.system(.subheadline, design: .monospaced))
								.textInputAutocapitalization(.never)
								.autocorrectionDisabled()
								.onSubmit { _isEditingFileName = false }
						} else {
							Text(_outputFileName + (_exportTIPA ? ".tipa" : ".ipa"))
								.font(.system(.subheadline, design: .monospaced))
								.lineLimit(2)
						}
					}
					Spacer()
					Button {
						_isEditingFileName.toggle()
					} label: {
						Image(systemName: _isEditingFileName ? "checkmark" : "square.and.pencil")
							.font(.title3)
					}
					.buttonStyle(.borderless)
				}
				HStack {
					Text("导出格式").font(.footnote).foregroundColor(.secondary)
					Spacer()
					Picker("", selection: $_exportTIPA) {
						Text("IPA").tag(false)
						Text("TIPA").tag(true)
					}
					.pickerStyle(.segmented)
					.frame(width: 200)
				}
			}
			.padding(.vertical, 4)
		} header: {
			Text("应用信息")
		}
	}
	
	@ViewBuilder
	private func _cert() -> some View {
		Section {
			if let cert = _selectedCert() {
				NavigationLink {
					CertificatesView(selectedCert: $_temporaryCertificate)
				} label: {
					EnSignCertRow(cert: cert)
				}
			} else {
				Text(.localized("No Certificate"))
					.font(.footnote)
					.foregroundColor(.disabled())
			}
			Toggle("仅修改配置不签名", isOn: Binding(
				get: { _temporaryOptions.signingOption == .onlyModify },
				set: { _temporaryOptions.signingOption = $0 ? .onlyModify : .default }
			))
		} header: {
			Text("签名证书")
		}
	}
	
	@ViewBuilder
	private func _modifyApp(for app: AppInfoPresentable) -> some View {
		Section {
			if let root = Storage.shared.getAppDirectory(for: app) {
				NavigationLink {
					SigningBundleFilesView(root: root, options: $_temporaryOptions)
				} label: {
					_iconLabel("修改 App 包内文件", icon: "folder.fill")
				}
			}
			NavigationLink {
				SigningFrameworksView(app: app, options: $_temporaryOptions.optional())
			} label: {
				_iconLabel("管理应用插件", icon: "slider.horizontal.3")
			}
			NavigationLink {
				SigningTweaksView(options: $_temporaryOptions)
			} label: {
				HStack {
					_iconLabel("添加第三方库", icon: "syringe")
					Spacer()
					Text("(\(_temporaryOptions.injectionFiles.count))").foregroundColor(.secondary)
				}
			}
			NavigationLink {
				SigningPlistEntriesView(options: $_temporaryOptions)
			} label: {
				_iconLabel("添加 Key - Value", icon: "list.bullet.rectangle")
			}
		} header: {
			Text("修改应用")
		}
	}
	
	@ViewBuilder
	private func _quickSettings() -> some View {
		Section {
			Toggle(isOn: $_temporaryOptions.post_installAppAfterSigned) {
				_iconLabel("签名完成后自动安装", icon: "square.and.arrow.down")
			}
			Toggle(isOn: Binding(
				get: { _temporaryOptions.fileSharing && _temporaryOptions.itunesFileSharing },
				set: { _temporaryOptions.fileSharing = $0; _temporaryOptions.itunesFileSharing = $0 }
			)) {
				_iconLabel("开启文件访问", icon: "folder")
			}
			Toggle(isOn: Binding(
				get: { _temporaryOptions.fileImportFix },
				set: { _temporaryOptions.fileImportFix = $0; _temporaryOptions.injectFileImportFixDylib = $0 }
			)) {
				_iconLabel("修复文件上传", icon: "arrow.up.doc")
			}
			Toggle(isOn: $_temporaryOptions.removeProvisioning) {
				_iconLabel("签名后移除描述文件", icon: "doc.text")
			}
			Toggle(isOn: $_temporaryOptions.removeURLScheme) {
				_iconLabel("移除应用跳转", icon: "link")
			}
			Toggle(isOn: $_temporaryOptions.experiment_replaceSubstrateWithEllekit) {
				_iconLabel("修复越狱依赖", icon: "wrench.and.screwdriver")
			}
			Toggle(isOn: Binding(
				get: { _temporaryOptions.batchCloneCount > 1 },
				set: { _temporaryOptions.batchCloneCount = $0 ? max(2, _temporaryOptions.batchCloneCount) : 1 }
			)) {
				_iconLabel("App 多开", icon: "square.on.square")
			}
			if _temporaryOptions.batchCloneCount > 1 {
				Stepper(value: $_temporaryOptions.batchCloneCount, in: 2...50) {
					Text("多开数量：\(_temporaryOptions.batchCloneCount)")
						.padding(.leading, 36)
				}
			}
			NavigationLink {
				SigningEntitlementsView(bindingValue: $_temporaryOptions.appEntitlementsFile)
			} label: {
				_iconLabel("替换 Entitlements", icon: "checkmark.shield")
			}
			Text("这些设置仅适用于此次签名，不会被保存为默认值。")
				.font(.footnote)
				.foregroundColor(.orange)
		} header: {
			Text("快捷设置")
		}
	}
	
	@ViewBuilder
	private func _advancedAndDylibs(for app: AppInfoPresentable) -> some View {
		Section {
			NavigationLink {
				Form { SigningOptionsView(
					options: $_temporaryOptions,
					temporaryOptions: _optionsManager.options
				)}
				.navigationTitle("高级签名选项")
			} label: {
				_iconLabel("高级签名选项", icon: "signature")
			}
		}
		
		Section {
			NavigationLink {
				SigningDylibView(app: app, options: $_temporaryOptions.optional())
			} label: {
				HStack {
					_iconLabel("主二进制依赖", icon: "link")
					Spacer()
					Text("\(_mainDylibCount)").foregroundColor(.secondary)
				}
			}
		} footer: {
			Text("以上为主可执行文件引用的动态库")
		}
	}
	
	@ViewBuilder
	private func _iconLabel(_ title: String, icon: String) -> some View {
		HStack(spacing: 14) {
			Image(systemName: icon)
				.foregroundColor(.secondary)
				.frame(width: 24)
			Text(title)
		}
	}
	
	@ViewBuilder
	private func _infoCell<V: View>(_ title: String, desc: String?, @ViewBuilder destination: () -> V) -> some View {
		NavigationLink {
			destination()
		} label: {
			LabeledContent(title) {
				Text(desc ?? .localized("Unknown"))
			}
		}
	}
	
	private func _defaultFileName() -> String {
		let df = DateFormatter()
		df.locale = Locale(identifier: "zh_CN")
		df.dateFormat = "yyyyMMdd_ahmm"
		let name = (_temporaryOptions.appName ?? app.name ?? "App").replacingOccurrences(of: "/", with: "_")
		let ver = _temporaryOptions.appVersion ?? app.version ?? "1.0"
		return "\(name)_\(ver)_\(df.string(from: Date()))"
	}
	
	private func _loadMainDylibCount() {
		guard let path = Storage.shared.getAppDirectory(for: app) else { return }
		let bundle = Bundle(url: path)
		let execPath = path.appendingPathComponent(bundle?.exec ?? "").relativePath
		_mainDylibCount = Zsign.listDylibs(appExecutable: execPath).count
	}
}

// MARK: - Extension: View (import)
extension SigningView {
	private func _start() {
		guard
			_selectedCert() != nil || _temporaryOptions.signingOption != .default
		else {
			UIAlertController.showAlertWithOk(
				title: .localized("No Certificate"),
				message: .localized("Please go to settings and import a valid certificate"),
				isCancel: true
			)
			return
		}

		let generator = UIImpactFeedbackGenerator(style: .light)
		generator.impactOccurred()
		_isSigning = true
		
		// 输出文件名在签名前保存，打包时使用
		let bid = _temporaryOptions.appIdentifier ?? app.identifier ?? ""
		let baseName = _outputFileName.trimmingCharacters(in: .whitespaces).isEmpty ? _defaultFileName() : _outputFileName
		let fileName = baseName + (_exportTIPA ? ".tipa" : ".ipa")
		if !bid.isEmpty {
			UserDefaults.standard.set(fileName, forKey: "EnSign.exportName.\(bid)")
		}
		
		let options = _temporaryOptions
		let cert = _selectedCert()
		let session = SignSession(
			appName: options.appName ?? app.name ?? "App",
			isBatch: options.batchCloneCount > 1
		)
		SignLog.shared.lines.removeAll()
		SignLog.shared.progress = 0
		SignLog.setProgress(0.05)
		SignProgressHelper.writeHeader(app: app, options: options, cert: cert)
		_signSession = session
		
		var signOptions = options
		// 安装由进度页处理，避免重复弹出
		signOptions.post_installAppAfterSigned = false
		
		FR.signPackageFile(
			app,
			using: signOptions,
			icon: appIcon,
			certificate: cert
		) { error in
			if let error {
				session.endDate = Date()
				SignLog.add("")
				SignLog.add("签名失败：\(error.localizedDescription)")
				SignLog.saveSession(appName: session.appName, success: false)
				session.status = .failure(error.localizedDescription)
				return
			}
			
			if
				options.post_deleteAppAfterSigned,
				!app.isSigned
			{
				Storage.shared.deleteApp(for: app)
			}
			
			Task { @MainActor in
				if !session.isBatch, let signed = SignProgressHelper.latestSigned() {
					session.isPackaging = true
					session.packageURL = await SignProgressHelper.package(app: signed, fileName: fileName)
					session.isPackaging = false
				}
				SignLog.add("")
				SignLog.add("==================")
				let resultName = session.isBatch ? String(options.batchCloneCount) + " 个副本" : fileName
				SignLog.add("签名完成：" + resultName)
				session.endDate = Date()
				SignLog.add("总耗时：\(SignLog.duration(session.elapsed))")
				SignLog.setProgress(1)
				SignLog.saveSession(appName: session.appName, success: true)
				session.status = .success
			}
		}
	}
}
